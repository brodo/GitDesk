//! A spike against real git for docs/adr/index.md#0173:
//! whether git keeps the conflict of a file after it was resolved, how
//! `git ls-files --resolve-undo` lists it, which command makes the conflict
//! again, and when git forgets it. Each operation GitDesk knows stops at each
//! kind of conflict of `f.txt`; the file is resolved each way GitDesk's
//! executor does and as a user in a terminal would, and what git does is
//! compared with a table of what it was seen to do.

const std = @import("std");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const t = sandbox.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

pub const Operation = enum { merge, rebase, cherry_pick, revert, stash_pop };

/// The kind of conflict, by what each side did to `f.txt`, in git's words: ours is the side the
/// status calls `head` (stage 2), in a rebase the branch rebased onto, and theirs `incoming`.
pub const Kind = enum {
    both_modified,
    both_added,
    deleted_by_us,
    deleted_by_them,

    /// What `f.txt` holds at the base and on each side, null where it doesn't exist.
    pub fn sides(kind: Kind) struct { base: ?[]const u8, ours: ?[]const u8, theirs: ?[]const u8 } {
        return switch (kind) {
            .both_modified => .{ .base = "base\n", .ours = "ours\n", .theirs = "theirs\n" },
            .both_added => .{ .base = null, .ours = "ours\n", .theirs = "theirs\n" },
            .deleted_by_us => .{ .base = "base\n", .ours = null, .theirs = "theirs\n" },
            .deleted_by_them => .{ .base = "base\n", .ours = "ours\n", .theirs = null },
        };
    }

    /// What `git status --porcelain` says of the conflicted file.
    fn code(kind: Kind) []const u8 {
        return switch (kind) {
            .both_modified => "UU",
            .both_added => "AA",
            .deleted_by_us => "DU",
            .deleted_by_them => "UD",
        };
    }
};

/// How the conflict is resolved: a side taken by GitDesk's executor, the head side (git's ours)
/// or the incoming side (git's theirs), or the file edited and added in a terminal.
const Way = enum { head, incoming, edit_add };

/// The command that is tried to make the conflict again.
const Remake = enum { checkout_merge, unresolve };

const repo_name = "work";

/// Sets `f.txt` of the working tree to `data`, or deletes it, and stages that.
fn setFile(s: *Sandbox, data: ?[]const u8) !void {
    if (data) |d| {
        try s.write(repo_name ++ "/f.txt", d);
        _ = try s.git(repo_name, &.{ "add", "--", "f.txt" });
    } else {
        _ = try s.git(repo_name, &.{ "rm", "--quiet", "--", "f.txt" });
    }
}

fn commitAll(s: *Sandbox, summary: []const u8) !void {
    _ = try s.git(repo_name, &.{ "commit", "--quiet", "--allow-empty", "-m", summary });
}

/// Runs `git <args>` in the repository: null if it succeeded, or what git said if it failed.
fn tryGit(s: *Sandbox, args: []const []const u8) !?[]const u8 {
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.shared.git,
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

/// A new repository whose `operation` stopped at a conflict of the kind `kind` in `f.txt`;
/// `other.txt` is a file the operation doesn't touch. The repository's path.
pub fn makeConflict(s: *Sandbox, operation: Operation, kind: Kind) ![]const u8 {
    const repo = try s.init(repo_name);
    const sides = kind.sides();
    try s.commitFile(repo_name, "other.txt", "other\n", "Add other");
    switch (operation) {
        .merge, .cherry_pick, .rebase => {
            if (sides.base) |base| try setFile(s, base);
            try commitAll(s, "Base");
            _ = try s.git(repo_name, &.{ "switch", "--quiet", "-c", "theirs" });
            try setFile(s, sides.theirs);
            try commitAll(s, "Theirs");
            _ = try s.git(repo_name, &.{ "switch", "--quiet", "main" });
            try setFile(s, sides.ours);
            try commitAll(s, "Ours");
            switch (operation) {
                .merge => try s.gitFails(repo_name, &.{ "merge", "--no-edit", "theirs" }),
                .cherry_pick => try s.gitFails(repo_name, &.{ "cherry-pick", "theirs" }),
                .rebase => {
                    // In a rebase, ours is the branch rebased onto.
                    _ = try s.git(repo_name, &.{ "switch", "--quiet", "theirs" });
                    try s.gitFails(repo_name, &.{ "rebase", "main" });
                },
                else => unreachable,
            }
        },
        .revert => {
            // Reverting a commit merges its parent (theirs) into the branch (ours), from it (the base).
            if (sides.theirs) |theirs| try setFile(s, theirs);
            try commitAll(s, "Theirs");
            if (sides.base) |base| try setFile(s, base) else try setFile(s, null);
            try commitAll(s, "Base");
            const reverted = std.mem.trimEnd(u8, try s.git(repo_name, &.{ "rev-parse", "HEAD" }), "\n");
            if (sides.ours) |ours| try setFile(s, ours) else try setFile(s, null);
            try commitAll(s, "Ours");
            try s.gitFails(repo_name, &.{ "revert", "--no-edit", reverted });
        },
        .stash_pop => {
            // The stash is theirs, the commit it was made on the base.
            if (sides.base) |base| try setFile(s, base);
            try commitAll(s, "Base");
            try setFile(s, sides.theirs);
            _ = try s.git(repo_name, &.{ "stash", "--quiet" });
            try setFile(s, sides.ours);
            try commitAll(s, "Ours");
            try s.gitFails(repo_name, &.{ "stash", "pop", "--quiet" });
        },
    }
    try expectEqualStrings(kind.code(), try code(s));
    return repo;
}

/// Resolves `f.txt` the way `way`, and checks that it is no longer conflicted.
fn resolve(s: *Sandbox, repo: []const u8, way: Way) !void {
    switch (way) {
        .head => try s.call(.@"Git.ResolveFile", repo, .{ .path = "f.txt", .choice = .head }),
        .incoming => try s.call(.@"Git.ResolveFile", repo, .{ .path = "f.txt", .choice = .incoming }),
        .edit_add => {
            try s.write(repo_name ++ "/f.txt", "edited\n");
            _ = try s.git(repo_name, &.{ "add", "--", "f.txt" });
        },
    }
    const after = try code(s);
    try expect(after.len == 0 or after[0] != 'U' and after[1] != 'U' and !std.mem.eql(u8, after, "AA"));
}

/// What `git status --porcelain` says of `f.txt`: its two letters, or "" without a change.
fn code(s: *Sandbox) ![]const u8 {
    const out = try s.git(repo_name, &.{ "status", "--porcelain=v1", "--", "f.txt" });
    return if (out.len < 2) "" else out[0..2];
}

/// What the working tree holds of `f.txt`: "absent", "markers" for a conflict, or its line.
fn fileState(s: *Sandbox) ![]const u8 {
    if (!try s.exists(repo_name ++ "/f.txt")) return "absent";
    const data = try s.read(repo_name ++ "/f.txt");
    if (std.mem.find(u8, data, "<<<<<<<") != null) return "markers";
    return std.mem.trimEnd(u8, data, "\n");
}

/// The stages git holds the conflict of `f.txt` from, as `git ls-files --resolve-undo` lists
/// them, e.g. "123", or "" if it lists nothing for it. Checks the format of each line,
/// `<mode> <object> <stage>\t<path>`, and that `-z` prints the same with NUL ends; fails if
/// another path is listed.
fn resolveUndo(s: *Sandbox) ![]const u8 {
    const lines = try s.git(repo_name, &.{ "ls-files", "--resolve-undo" });
    const nul = try s.git(repo_name, &.{ "ls-files", "--resolve-undo", "-z" });
    const same = try s.arena().dupe(u8, lines);
    std.mem.replaceScalar(u8, same, '\n', 0);
    try expectEqualStrings(same, nul);
    var stages: std.ArrayList(u8) = .empty;
    var entries = std.mem.splitScalar(u8, nul, 0);
    while (entries.next()) |entry| {
        if (entry.len == 0) continue;
        const tab = std.mem.findScalar(u8, entry, '\t').?;
        try expectEqualStrings("f.txt", entry[tab + 1 ..]);
        var fields = std.mem.splitScalar(u8, entry[0..tab], ' ');
        const mode = fields.next().?;
        const object = fields.next().?;
        const stage = fields.next().?;
        try expectEqual(null, fields.next());
        try expectEqualStrings("100644", mode);
        try expectEqual(40, object.len);
        for (object) |c| try expect(std.ascii.isHex(c));
        try expectEqual(1, stage.len);
        try expect(stage[0] >= '1' and stage[0] <= '3');
        try stages.append(s.arena(), stage[0]);
    }
    return stages.items;
}

/// One case of the table: the operation stops at the conflict, it is resolved, and the command
/// is tried. What was seen, as `<stages listed> <remake ok|fails> <status> <file>`.
fn observe(operation: Operation, kind: Kind, way: Way, remake: Remake) ![]const u8 {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try makeConflict(s, operation, kind);
    // Nothing is held before a resolution.
    try expectEqualStrings("", try resolveUndo(s));
    try resolve(s, repo, way);
    const stages = try resolveUndo(s);
    const ok = null == switch (remake) {
        .checkout_merge => try tryGit(s, &.{ "checkout", "-m", "--", "f.txt" }),
        .unresolve => try tryGit(s, &.{ "update-index", "--unresolve", "--", "f.txt" }),
    };
    const status = try code(s);
    const left = try resolveUndo(s);
    return std.testing.allocator.dupe(u8, try s.arena().print("{s} {s} {s} {s} {s}", .{
        dash(stages),
        if (ok) "ok" else "fails",
        dash(status),
        try fileState(s),
        dash(left),
    }));
}

fn dash(text: []const u8) []const u8 {
    return if (text.len == 0) "-" else text;
}

const Case = struct { Kind, Way, Remake, []const u8 };

/// What git was seen to do, as `<stages listed> <remake ok|fails> <status after> <file after>
/// <stages listed after>`. It is the same for every operation: git keeps the conflict of a file
/// resolved by any way, whatever made it, also a resolution that removed the file.
const seen = [_]Case{
    // Each way of resolving keeps the stages the conflict had, and both commands make it again.
    // `checkout -m` writes the file with conflict markers again; `update-index --unresolve` puts
    // the stages back into the index and leaves the file as the resolution wrote it.
    .{ .both_modified, .head, .checkout_merge, "123 ok UU markers -" },
    .{ .both_modified, .head, .unresolve, "123 ok UU ours -" },
    .{ .both_modified, .incoming, .checkout_merge, "123 ok UU markers -" },
    .{ .both_modified, .incoming, .unresolve, "123 ok UU theirs -" },
    .{ .both_modified, .edit_add, .checkout_merge, "123 ok UU markers -" },
    .{ .both_modified, .edit_add, .unresolve, "123 ok UU edited -" },
    // No base: stages 2 and 3 only, and `checkout -m` merges from an empty one.
    .{ .both_added, .head, .checkout_merge, "23 ok AA markers -" },
    .{ .both_added, .head, .unresolve, "23 ok AA ours -" },
    .{ .both_added, .incoming, .checkout_merge, "23 ok AA markers -" },
    .{ .both_added, .incoming, .unresolve, "23 ok AA theirs -" },
    .{ .both_added, .edit_add, .checkout_merge, "23 ok AA markers -" },
    .{ .both_added, .edit_add, .unresolve, "23 ok AA edited -" },
    // Deleted by us: stages 1 and 3. Surprising: git keeps the conflict, also after `git rm`,
    // but `checkout -m` can't make it again (it has no stage 2 to merge) and fails, changing
    // nothing; `update-index --unresolve` does, and leaves the file as it was.
    .{ .deleted_by_us, .head, .checkout_merge, "13 fails - absent 13" },
    .{ .deleted_by_us, .head, .unresolve, "13 ok DU absent -" },
    .{ .deleted_by_us, .incoming, .checkout_merge, "13 fails A  theirs 13" },
    .{ .deleted_by_us, .incoming, .unresolve, "13 ok DU theirs -" },
    .{ .deleted_by_us, .edit_add, .checkout_merge, "13 fails A  edited 13" },
    .{ .deleted_by_us, .edit_add, .unresolve, "13 ok DU edited -" },
    // Deleted by them: stages 1 and 2; the same.
    .{ .deleted_by_them, .head, .checkout_merge, "12 fails - ours 12" },
    .{ .deleted_by_them, .head, .unresolve, "12 ok UD ours -" },
    .{ .deleted_by_them, .incoming, .checkout_merge, "12 fails D  absent 12" },
    .{ .deleted_by_them, .incoming, .unresolve, "12 ok UD absent -" },
    .{ .deleted_by_them, .edit_add, .checkout_merge, "12 fails M  edited 12" },
    .{ .deleted_by_them, .edit_add, .unresolve, "12 ok UD edited -" },
};

test "git keeps the conflict of a file resolved in each way, and makes it again" {
    var mismatches: usize = 0;
    for (std.enums.values(Operation)) |operation| for (seen) |case| {
        const kind, const way, const remake, const expected = case;
        const got = try observe(operation, kind, way, remake);
        defer std.testing.allocator.free(got);
        if (!std.mem.eql(u8, expected, got)) {
            mismatches += 1;
            std.debug.print("{t} {t} {t} {t}: expected \"{s}\", got \"{s}\"\n", .{
                operation, kind, way, remake, expected, got,
            });
        }
    };
    try expectEqual(0, mismatches);
}

test "GitDesk's undo makes each kind of conflict again, the file with markers where both sides have it" {
    for (std.enums.values(Kind)) |kind| for ([_]Way{ .head, .incoming }) |way| {
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try makeConflict(s, .merge, kind);
        try resolve(s, repo, way);
        const left = try fileState(s);
        try s.call(.@"Git.ResolveFile", repo, .{ .path = "f.txt", .choice = .undo });
        try expectEqualStrings(kind.code(), try code(s));
        try expectEqualStrings("", try resolveUndo(s));
        // A side deleted the file: it stays as the resolution left it.
        const both = kind == .both_modified or kind == .both_added;
        try expectEqualStrings(if (both) "markers" else left, try fileState(s));
    };
}

test "git forgets the conflicts it keeps of the files resolved when a command stops again" {
    var result: std.ArrayList(u8) = .empty;
    const a = std.testing.allocator;
    defer result.deinit(a);
    {
        // A rebase of two commits, each conflicting in a file of its own.
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try s.init(repo_name);
        try s.write(repo_name ++ "/f.txt", "base\n");
        try s.write(repo_name ++ "/g.txt", "base\n");
        _ = try s.git(repo_name, &.{ "add", "." });
        try commitAll(s, "Base");
        _ = try s.git(repo_name, &.{ "switch", "--quiet", "-c", "theirs" });
        try setFile(s, "theirs\n");
        try commitAll(s, "F");
        try s.write(repo_name ++ "/g.txt", "theirs\n");
        _ = try s.git(repo_name, &.{ "add", "g.txt" });
        try commitAll(s, "G");
        _ = try s.git(repo_name, &.{ "switch", "--quiet", "main" });
        try setFile(s, "ours\n");
        try s.write(repo_name ++ "/g.txt", "ours\n");
        _ = try s.git(repo_name, &.{ "add", "g.txt" });
        try commitAll(s, "Ours");
        _ = try s.git(repo_name, &.{ "switch", "--quiet", "theirs" });
        try s.gitFails(repo_name, &.{ "rebase", "main" });
        try s.call(.@"Git.ResolveFile", repo, .{ .path = "f.txt", .choice = .incoming });
        try result.print(a, "resolved:{s}", .{try resolvedPaths(s)});
        // Continued, git stops at the next commit's conflict: the continue is done (ADR 0187).
        try s.call(.@"Git.Continue", repo, {});
        try result.print(a, " next:{s}", .{try resolvedPaths(s)});
        try s.call(.@"Git.ResolveFile", repo, .{ .path = "g.txt", .choice = .incoming });
        try result.print(a, " next-resolved:{s}", .{try resolvedPaths(s)});
    }
    for ([_][]const u8{ "merge", "pop", "cherry-pick", "commit-in-rebase" }) |then| {
        // A merge resolved and committed, then a command that stops at a conflict in another file,
        // or a rebase resolved and committed by hand, which still waits.
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try makeConflict(s, .merge, .both_modified);
        try resolve(s, repo, .incoming);
        try s.call(.@"Git.Continue", repo, {});
        try s.commitFile(repo_name, "g.txt", "base\n", "G");
        if (std.mem.eql(u8, then, "pop")) {
            try s.write(repo_name ++ "/g.txt", "stashed\n");
            _ = try s.git(repo_name, &.{ "stash", "--quiet" });
            try s.commitFile(repo_name, "g.txt", "ours\n", "G ours");
            try s.gitFails(repo_name, &.{ "stash", "pop", "--quiet" });
        } else {
            _ = try s.git(repo_name, &.{ "switch", "--quiet", "-c", "second" });
            try s.commitFile(repo_name, "g.txt", "second\n", "G second");
            _ = try s.git(repo_name, &.{ "switch", "--quiet", "main" });
            try s.commitFile(repo_name, "g.txt", "ours\n", "G ours");
            if (std.mem.eql(u8, then, "merge")) {
                try s.gitFails(repo_name, &.{ "merge", "--no-edit", "second" });
            } else if (std.mem.eql(u8, then, "cherry-pick")) {
                try s.gitFails(repo_name, &.{ "cherry-pick", "second" });
            } else {
                _ = try s.git(repo_name, &.{ "switch", "--quiet", "second" });
                try s.gitFails(repo_name, &.{ "rebase", "main" });
                try s.call(.@"Git.ResolveFile", repo, .{ .path = "g.txt", .choice = .incoming });
                _ = try s.git(repo_name, &.{ "commit", "--quiet", "-m", "By hand" });
                try expectEqual(.rebase, (try s.status(repo)).operation.?);
            }
        }
        try result.print(a, " {s}:{s}", .{ then, try resolvedPaths(s) });
    }
    // Surprising: the conflict of a file resolved is kept past a commit, also one by hand while
    // a rebase waits, and each command that stops at a conflict forgets it, the next pick of a
    // rebase too.
    try expectEqualStrings(
        "resolved:f.txt next:- next-resolved:g.txt merge:- pop:- cherry-pick:- commit-in-rebase:g.txt",
        result.items,
    );
}

/// When git forgets the conflict of `f.txt`, resolved by taking theirs, in `operation`: after
/// another file is added, after the operation is continued (a stash pop has nothing to continue:
/// the resolution is committed), after it is given up, and after `git reset --merge`. For each,
/// the stages still listed, and after the continue, whether `update-index --unresolve` still
/// makes the conflict, and the status of `f.txt` then.
fn forgetting(operation: Operation) ![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(std.testing.allocator);
    const gpa = std.testing.allocator;
    {
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try makeConflict(s, operation, .both_modified);
        try resolve(s, repo, .incoming);
        try s.write(repo_name ++ "/other.txt", "other, edited\n");
        _ = try s.git(repo_name, &.{ "add", "--", "other.txt" });
        try result.print(gpa, "add:{s}", .{dash(try resolveUndo(s))});
        if (operation == .stash_pop) {
            _ = try s.git(repo_name, &.{ "commit", "--quiet", "-m", "Resolved" });
        } else {
            try s.call(.@"Git.Continue", repo, {});
        }
        try expectEqual(null, (try s.status(repo)).operation);
        try result.print(gpa, " continue:{s}", .{dash(try resolveUndo(s))});
        const unresolved = null == try tryGit(s, &.{ "update-index", "--unresolve", "--", "f.txt" });
        try result.print(gpa, " then-unresolve:{s}/{s}", .{ if (unresolved) "ok" else "fails", dash(try code(s)) });
    }
    {
        // After the operation ended: what else makes git forget.
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try makeConflict(s, operation, .both_modified);
        try resolve(s, repo, .incoming);
        if (operation == .stash_pop) {
            _ = try s.git(repo_name, &.{ "commit", "--quiet", "-m", "Resolved" });
        } else {
            try s.call(.@"Git.Continue", repo, {});
        }
        try s.commitFile(repo_name, "other.txt", "other, committed\n", "Change other");
        try result.print(gpa, " commit:{s}", .{dash(try resolveUndo(s))});
        _ = try s.git(repo_name, &.{ "switch", "--quiet", "-c", "elsewhere" });
        try result.print(gpa, " switch:{s}", .{dash(try resolveUndo(s))});
        _ = try s.git(repo_name, &.{ "reset", "--quiet" });
        try result.print(gpa, " reset:{s}", .{dash(try resolveUndo(s))});
        // A switch that changes the files: HEAD~1 has `other.txt` as it was.
        _ = try s.git(repo_name, &.{ "switch", "--quiet", "--detach", "HEAD~1" });
        try result.print(gpa, " detach:{s}", .{dash(try resolveUndo(s))});
        _ = try s.git(repo_name, &.{ "reset", "--quiet", "--hard" });
        try result.print(gpa, " hard:{s}", .{dash(try resolveUndo(s))});
    }
    for ([_][]const u8{ "abort", "reset-merge" }) |how| {
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try makeConflict(s, operation, .both_modified);
        try resolve(s, repo, .incoming);
        if (std.mem.eql(u8, how, "abort")) {
            if (operation == .stash_pop) {
                // Once its last conflict is resolved, nothing of a stash pop waits to be given up.
                _ = try s.expectFailure(.@"Git.Abort", repo, {});
            } else {
                try s.call(.@"Git.Abort", repo, {});
            }
        } else {
            _ = try s.git(repo_name, &.{ "reset", "--quiet", "--merge" });
        }
        try result.print(gpa, " {s}:{s}", .{ how, dash(try resolveUndo(s)) });
    }
    return result.toOwnedSlice(gpa);
}

/// The paths `git ls-files --resolve-undo -z` lists, once each, joined by commas, or "-".
fn resolvedPaths(s: *Sandbox) ![]const u8 {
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

test "git forgets the conflicts it keeps when the operation ends" {
    // Surprising: git doesn't forget when the operation ends. Continuing it, committing, switching
    // to a new branch and a mixed reset all keep the conflict, and `update-index --unresolve`
    // makes it again with no operation in progress. Only what resets the index from a tree
    // forgets it: giving up the operation, `reset --merge`, a switch that changes files.
    const after = "add:123 continue:123 then-unresolve:ok/UU commit:123 switch:123 reset:123 detach:- hard:-";
    const expected = [_]struct { Operation, []const u8 }{
        .{ .merge, after ++ " abort:- reset-merge:-" },
        .{ .rebase, after ++ " abort:- reset-merge:-" },
        .{ .cherry_pick, after ++ " abort:- reset-merge:-" },
        .{ .revert, after ++ " abort:- reset-merge:-" },
        // Once a stash pop's last conflict is resolved, nothing waits: there is nothing to give up,
        // and git keeps the conflict.
        .{ .stash_pop, after ++ " abort:123 reset-merge:-" },
    };
    var mismatches: usize = 0;
    for (expected) |case| {
        const operation, const want = case;
        const got = try forgetting(operation);
        defer std.testing.allocator.free(got);
        if (!std.mem.eql(u8, want, got)) {
            mismatches += 1;
            std.debug.print("{t}: expected \"{s}\", got \"{s}\"\n", .{ operation, want, got });
        }
    }
    try expectEqual(0, mismatches);
}

/// How a conflicted file is taken into the index, or out of it, by GitDesk's executors: the
/// file added as the working tree has it (`Git.Add` of it), every change added so (`Git.Add` of
/// no path), its entry set to the last commit's (`Git.ResetIndex` of it), or every entry set so
/// (`Git.ResetIndex` of all).
pub const Indexing = enum { add, add_all, reset, reset_all };

/// A merge stopped at a conflict of the kind `kind` in `f.txt`, which `how` takes into the
/// index or out of it. What was seen, as `<git status --porcelain> <change of f.txt in the
/// status> <conflicted files> <files resolved in the status> <stages listed> <file>
/// <unresolve ok|fails>/<git status --porcelain after>`.
fn indexed(kind: Kind, how: Indexing) ![]const u8 {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try makeConflict(s, .merge, kind);
    switch (how) {
        .add => try s.call(.@"Git.Add", repo, .{ .paths = &.{"f.txt"} }),
        .add_all => try s.call(.@"Git.Add", repo, .{ .paths = &.{} }),
        .reset => try s.call(.@"Git.ResetIndex", repo, .{ .path = "f.txt" }),
        .reset_all => try s.call(.@"Git.ResetIndex", repo, .{}),
    }
    const status = try s.status(repo);
    try expectEqual(.merge, status.operation.?);
    var change: []const u8 = "-";
    for (status.changes) |c| if (std.mem.eql(u8, c.path, "f.txt")) {
        change = @tagName(c.kind);
    };
    var resolved: std.ArrayList(u8) = .empty;
    for (status.resolved) |path| {
        if (resolved.items.len != 0) try resolved.append(s.arena(), ',');
        try resolved.appendSlice(s.arena(), path);
    }
    const stages = try resolveUndo(s);
    const file = try fileState(s);
    const before = try code(s);
    const ok = null == try tryGit(s, &.{ "update-index", "--unresolve", "--", "f.txt" });
    return std.testing.allocator.dupe(u8, try s.arena().print("{s} {s} {d} {s} {s} {s} {s}/{s}", .{
        dash(before),
        change,
        status.conflicts.len,
        dash(resolved.items),
        dash(stages),
        file,
        if (ok) "ok" else "fails",
        dash(try code(s)),
    }));
}

test "git resolves a conflicted file added, or set to the last commit, and keeps its conflict" {
    // Each way the file is no longer conflicted, the status names it among the files resolved,
    // and `update-index --unresolve` makes its conflict again. The working tree keeps what the
    // conflict left: the markers, or the side that has the file. Added, the index holds that; set
    // to the last commit, it holds the last commit's file, or none, as after `git rm --cached`.
    const expected = [_]struct { Kind, Indexing, []const u8 }{
        .{ .both_modified, .add, "M  modified 0 f.txt 123 markers ok/UU" },
        .{ .both_modified, .add_all, "M  modified 0 f.txt 123 markers ok/UU" },
        .{ .both_modified, .reset, " M modified 0 f.txt 123 markers ok/UU" },
        .{ .both_modified, .reset_all, " M modified 0 f.txt 123 markers ok/UU" },
        .{ .both_added, .add, "M  modified 0 f.txt 23 markers ok/AA" },
        .{ .both_added, .add_all, "M  modified 0 f.txt 23 markers ok/AA" },
        .{ .both_added, .reset, " M modified 0 f.txt 23 markers ok/AA" },
        .{ .both_added, .reset_all, " M modified 0 f.txt 23 markers ok/AA" },
        // The last commit has no file: added, it is new; set to the last commit, git doesn't
        // track it.
        .{ .deleted_by_us, .add, "A  added 0 f.txt 13 theirs ok/DU" },
        .{ .deleted_by_us, .add_all, "A  added 0 f.txt 13 theirs ok/DU" },
        .{ .deleted_by_us, .reset, "?? untracked 0 f.txt 13 theirs ok/DU" },
        .{ .deleted_by_us, .reset_all, "?? untracked 0 f.txt 13 theirs ok/DU" },
        // The working tree holds our side, the last commit's file: no change either way.
        .{ .deleted_by_them, .add, "- - 0 f.txt 12 ours ok/UD" },
        .{ .deleted_by_them, .add_all, "- - 0 f.txt 12 ours ok/UD" },
        .{ .deleted_by_them, .reset, "- - 0 f.txt 12 ours ok/UD" },
        .{ .deleted_by_them, .reset_all, "- - 0 f.txt 12 ours ok/UD" },
    };
    var mismatches: usize = 0;
    for (expected) |case| {
        const kind, const how, const want = case;
        const got = try indexed(kind, how);
        defer std.testing.allocator.free(got);
        if (!std.mem.eql(u8, want, got)) {
            mismatches += 1;
            std.debug.print("{t} {t}: expected \"{s}\", got \"{s}\"\n", .{ kind, how, want, got });
        }
    }
    try expectEqual(0, mismatches);
}

/// A file of `noUndo` that git holds no conflict of.
const NotHeld = enum {
    /// `other.txt`, which git tracks and the operation didn't touch.
    untouched,
    /// `missing.txt`, which git doesn't track.
    untracked,
    /// `f.txt`, still conflicted.
    conflicted,
};

/// What `git update-index --unresolve` and GitDesk's undo do with a file git holds no conflict
/// of, while `operation` waits at the conflict of `f.txt`: `<exit code> "<what git said>" <the
/// file's status after>`, and GitDesk's `ok` or `fails:<error>:<why>`.
fn noUndo(operation: Operation, file: NotHeld) ![]const u8 {
    const path = switch (file) {
        .untouched => "other.txt",
        .untracked => "missing.txt",
        .conflicted => "f.txt",
    };
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try makeConflict(s, operation, .both_modified);
    var run: sandbox.exec.git.Run = .{
        .git = &s.executors.shared.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = try s.path(repo_name),
        .env = &s.harness_env,
    };
    const output = try run.exec(&.{ "update-index", "--unresolve", "--", path });
    const said = std.mem.trimEnd(u8, try s.arena().print("{s}{s}", .{ output.stdout, output.stderr }), "\n");
    const after = try s.git(repo_name, &.{ "status", "--porcelain=v1", "--", path });

    const g = try Sandbox.create();
    defer g.destroy();
    const repo = try makeConflict(g, operation, .both_modified);
    const gitdesk: []const u8 = if (g.call(.@"Git.ResolveFile", repo, .{ .path = path, .choice = .undo })) |_|
        "ok"
    else |e| switch (e) {
        error.OpFailed => try g.arena().print("fails:{t}:{s}", .{ g.failure.?.name, g.failure.?.cause }),
        else => return e,
    };
    return std.testing.allocator.dupe(u8, try s.arena().print("{d} \"{s}\" {s} gitdesk:{s}", .{
        output.code,
        said,
        dash(if (after.len >= 2) after[0..2] else ""),
        gitdesk,
    }));
}

test "git makes no conflict again of a file it holds none of, and says nothing" {
    // Surprising: `update-index --unresolve` of a file git holds no conflict of succeeds, says
    // nothing and changes nothing, in a merge too, where MERGE_HEAD is there: git has no words
    // for it. GitDesk's undo reads the stages after it, and fails with its own words where there
    // are none; of a file still conflicted, it changes nothing either.
    const none = "0 \"\" - gitdesk:fails:Git.Failed:git holds no conflict of ";
    const expected = [_]struct { Operation, NotHeld, []const u8 }{
        .{ .merge, .untouched, none ++ "other.txt to make again" },
        .{ .merge, .untracked, none ++ "missing.txt to make again" },
        .{ .merge, .conflicted, "0 \"\" UU gitdesk:ok" },
        .{ .rebase, .untouched, none ++ "other.txt to make again" },
        .{ .rebase, .untracked, none ++ "missing.txt to make again" },
        .{ .rebase, .conflicted, "0 \"\" UU gitdesk:ok" },
        .{ .cherry_pick, .untouched, none ++ "other.txt to make again" },
        .{ .stash_pop, .untouched, none ++ "other.txt to make again" },
    };
    var mismatches: usize = 0;
    for (expected) |case| {
        const operation, const file, const want = case;
        const got = try noUndo(operation, file);
        defer std.testing.allocator.free(got);
        if (!std.mem.eql(u8, want, got)) {
            mismatches += 1;
            std.debug.print("{t} {t}: expected \"{s}\", got \"{s}\"\n", .{ operation, file, want, got });
        }
    }
    try expectEqual(0, mismatches);
}
