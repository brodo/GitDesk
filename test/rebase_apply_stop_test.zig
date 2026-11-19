//! What a rebase that applies patches (`rebase-apply` without `applying`) does where it stops at a
//! patch that doesn't apply, with no file conflicted and the index as HEAD has it, as a `git am`
//! without `--3way` does; and what continuing and skipping then do, in a terminal and in GitDesk
//! (docs/adr/0181-a-rebase-that-applies-patches-skips-a-patch-not-applied-by-its-own-action.md).
//! What git does is compared with tables of what it was seen to do, by git 2.54.0 (Apple Git-157).
//!
//! A rebase that applies patches runs `git am --rebasing`, which always falls back to a three-way
//! merge (`rebase-apply/threeway` is `t`, whatever `am.threeWay` says): a patch whose content
//! conflicts stops conflicted. It stops with nothing conflicted where the merge can't be built or
//! can't run: a patch with no blobs to merge (a change of the mode alone, of a file the new base
//! deleted), a patch `git apply` refuses (`--whitespace=error`, or `apply.whitespace = error`), and
//! a merge that would overwrite an untracked file. GitDesk's own rebase, `git rebase <branch>`,
//! runs the apply backend where `rebase.backend = apply`, and so stops so too. GitDesk's status
//! says the patch is not applied, `Git.Continue` fails and runs nothing, and `Git.Skip` drops the
//! commit as `git rebase --skip` does.

const std = @import("std");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const M = sandbox.M;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const repo_name = "work";
const folder = repo_name ++ "/.git/rebase-apply";

/// The five lines of `a.txt`, with `word` the third.
fn linesWith(comptime word: []const u8) []const u8 {
    return "one\ntwo\n" ++ word ++ "\nfour\nfive\n";
}

/// How a rebase that applies patches stops.
const Stop = enum {
    /// GitDesk's rebase with `rebase.backend = apply`: the first of two patches makes `a.txt`
    /// executable, and the branch rebased onto deleted it. A change of the mode alone names no
    /// blob: git can't merge it, and doesn't apply it.
    mode_of_deleted,
    /// GitDesk's rebase with `rebase.backend = apply` and `apply.whitespace = error`: the patch
    /// adds a line with a trailing space, and neither applying it nor the merge accept it.
    whitespace_config,
    /// The same, started in a terminal with `git rebase --apply --whitespace=error`.
    whitespace_option,
    /// `git rebase --apply` in a terminal: the first patch conflicts and is resolved to its side,
    /// and an untracked file is made that the second patch adds; continuing stops at the second.
    untracked_in_way,
    /// For comparison: the patch conflicts and the conflict is resolved to the branch rebased
    /// onto, as ADR 0092 has it.
    resolved_ours,
};

/// Runs `git <args>` in the repository: its output and exit code.
fn run(s: *Sandbox, args: []const []const u8) !sandbox.exec.git.Output {
    var r: sandbox.exec.git.Run = .{
        .git = &s.executors.git,
        .io = s.io,
        .arena = s.arena(),
        .cwd = try s.path(repo_name),
        .env = &s.harness_env,
    };
    return r.exec(args);
}

fn trimmed(text: []const u8) []const u8 {
    return std.mem.trimEnd(u8, text, "\n");
}

/// The subjects of the current branch, newest first, joined by commas.
fn subjects(s: *Sandbox) ![]const u8 {
    const out = trimmed(try s.git(repo_name, &.{ "log", "--format=%s" }));
    return std.mem.replaceOwned(u8, s.arena(), out, "\n", ",");
}

/// A repository with `a.txt` on main and the branch `topic` from it, current.
fn prepare(s: *Sandbox) ![]const u8 {
    const repo = try s.init(repo_name);
    try s.commitFile(repo_name, "a.txt", linesWith("base"), "Add a");
    _ = try s.git(repo_name, &.{ "switch", "--quiet", "-c", "topic" });
    return repo;
}

/// Commits on main and goes back to `topic`.
fn onMain(s: *Sandbox, file: []const u8, data: ?[]const u8, summary: []const u8) !void {
    _ = try s.git(repo_name, &.{ "switch", "--quiet", "main" });
    if (data) |content| {
        try s.commitFile(repo_name, file, content, summary);
    } else {
        _ = try s.git(repo_name, &.{ "rm", "--quiet", "--", file });
        _ = try s.git(repo_name, &.{ "commit", "--quiet", "-m", summary });
    }
    _ = try s.git(repo_name, &.{ "switch", "--quiet", "topic" });
}

/// Commits a change of the mode of `a.txt` alone, "Make a executable", and checks the file out
/// again, so that the working tree has its mode too.
fn makeExecutable(s: *Sandbox) !void {
    _ = try s.git(repo_name, &.{ "update-index", "--chmod=+x", "--", "a.txt" });
    _ = try s.git(repo_name, &.{ "commit", "--quiet", "-m", "Make a executable" });
    _ = try s.git(repo_name, &.{ "checkout", "--quiet", "--", "a.txt" });
    try expectEqualStrings("", try s.git(repo_name, &.{ "status", "--porcelain" }));
}

/// A repository whose rebase of `topic` onto main stopped the way `stop`; its path.
fn makeStop(s: *Sandbox, stop: Stop) ![]const u8 {
    const repo = try prepare(s);
    switch (stop) {
        .mode_of_deleted => {
            try makeExecutable(s);
            try s.commitFile(repo_name, "e.txt", "e\n", "Add e");
            try onMain(s, "a.txt", null, "Delete a");
            _ = try s.git(repo_name, &.{ "config", "rebase.backend", "apply" });
            _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
        },
        .whitespace_config, .whitespace_option => {
            try s.commitFile(repo_name, "a.txt", linesWith("trailing "), "Change a with a trailing space");
            try onMain(s, "z.txt", "z\n", "Add z");
            if (stop == .whitespace_config) {
                _ = try s.git(repo_name, &.{ "config", "rebase.backend", "apply" });
                _ = try s.git(repo_name, &.{ "config", "apply.whitespace", "error" });
                _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "main" });
            } else {
                try s.gitFails(repo_name, &.{ "rebase", "--quiet", "--apply", "--whitespace=error", "main" });
            }
        },
        .untracked_in_way => {
            try s.commitFile(repo_name, "a.txt", linesWith("theirs"), "Change a on topic");
            try s.commitFile(repo_name, "x.txt", "x\n", "Add x");
            try onMain(s, "a.txt", linesWith("ours"), "Change a on main");
            try s.gitFails(repo_name, &.{ "rebase", "--quiet", "--apply", "main" });
            try s.write(repo_name ++ "/x.txt", "mine\n");
            // In a rebase, theirs is the commit picked.
            _ = try s.git(repo_name, &.{ "checkout", "--quiet", "--theirs", "--", "a.txt" });
            _ = try s.git(repo_name, &.{ "add", "--", "a.txt" });
            try s.gitFails(repo_name, &.{ "rebase", "--continue" });
        },
        .resolved_ours => {
            try s.commitFile(repo_name, "a.txt", linesWith("theirs"), "Change a on topic");
            try onMain(s, "a.txt", linesWith("ours"), "Change a on main");
            try s.gitFails(repo_name, &.{ "rebase", "--quiet", "--apply", "main" });
            _ = try s.git(repo_name, &.{ "checkout", "--quiet", "--ours", "--", "a.txt" });
            _ = try s.git(repo_name, &.{ "add", "--", "a.txt" });
        },
    }
    try expect(try s.exists(folder));
    try expect(!try s.exists(folder ++ "/applying"));
    return repo;
}

fn yesNo(b: bool) []const u8 {
    return if (b) "y" else "n";
}

/// What a stop leaves, to git and to GitDesk: `unmerged:<n> index:<same|differs> threeway:<t|f>
/// merge-index:<y|n> rebasing:<y|n> at:<next>/<last> subject:<first line of final-commit>`, then
/// what GitDesk's status says: `status:<operation> conflicts:<n> not-applied:<y|n> patch:<subject>`.
fn describe(s: *Sandbox, repo: []const u8) ![]const u8 {
    const unmerged = try s.git(repo_name, &.{ "ls-files", "--unmerged" });
    const index_same = (try run(s, &.{ "diff-index", "--cached", "--quiet", "HEAD", "--" })).code == 0;
    const final = try s.read(folder ++ "/final-commit");
    const status = try s.status(repo);
    return s.arena().print(
        "unmerged:{d} index:{s} threeway:{s} merge-index:{s} rebasing:{s} at:{s}/{s} subject:{s}" ++
            " status:{t} conflicts:{d} not-applied:{s} patch:{s}",
        .{
            std.mem.count(u8, unmerged, "\n"),
            if (index_same) "same" else "differs",
            trimmed(try s.read(folder ++ "/threeway")),
            yesNo(try s.exists(folder ++ "/patch-merge-index")),
            yesNo(try s.exists(folder ++ "/rebasing")),
            trimmed(try s.read(folder ++ "/next")),
            trimmed(try s.read(folder ++ "/last")),
            final[0 .. std.mem.findScalar(u8, final, '\n') orelse final.len],
            status.operation.?,
            status.conflicts.len,
            yesNo(status.patchNotApplied),
            status.patch orelse "-",
        },
    );
}

/// What happened after a command: `waits` or `over`, and the subjects of the branch.
fn after(s: *Sandbox) ![]const u8 {
    return s.arena().print("{s} log:{s}", .{ if (try s.exists(folder)) "waits" else "over", try subjects(s) });
}

/// What `git rebase <command>` did: `ok` or `fails:<why>`, and `after`.
fn terminal(s: *Sandbox, command: []const u8) ![]const u8 {
    const output = try run(s, &.{ "rebase", command });
    const said = try s.arena().print("{s}{s}", .{ output.stdout, output.stderr });
    const why: []const u8 = if (output.code == 0)
        "ok"
    else if (std.mem.find(u8, said, "No changes - did you forget to use 'git add'?") != null)
        "fails:no-changes"
    else
        said;
    return s.arena().print("{s} {s}", .{ why, try after(s) });
}

/// What `effect` of GitDesk did: `ok` or `fails`, and `after`.
fn gitdesk(s: *Sandbox, comptime effect: M.Effect, repo: []const u8) ![]const u8 {
    const ended: []const u8 = if (s.call(effect, repo, {})) |_| "ok" else |e| switch (e) {
        error.OpFailed => "fails",
        else => |other| return other,
    };
    return s.arena().print("{s} {s}", .{ ended, try after(s) });
}

/// One stop: what it leaves, then in a sandbox each, what `git rebase --continue`, `git rebase
/// --skip`, GitDesk's continuing and GitDesk's skipping do.
fn observe(stop: Stop) ![]const u8 {
    const gpa = std.testing.allocator;
    var result: std.ArrayList(u8) = .empty;
    errdefer result.deinit(gpa);
    {
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try makeStop(s, stop);
        try result.appendSlice(gpa, try describe(s, repo));
        try result.print(gpa, "\n  continue: {s}", .{try terminal(s, "--continue")});
    }
    {
        const s = try Sandbox.create();
        defer s.destroy();
        _ = try makeStop(s, stop);
        try result.print(gpa, "\n  skip: {s}", .{try terminal(s, "--skip")});
    }
    {
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try makeStop(s, stop);
        try result.print(gpa, "\n  Git.Continue: {s}", .{try gitdesk(s, .@"Git.Continue", repo)});
    }
    {
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try makeStop(s, stop);
        try result.print(gpa, "\n  Git.Skip: {s}", .{try gitdesk(s, .@"Git.Skip", repo)});
    }
    return result.toOwnedSlice(gpa);
}

/// What git was seen to do, at each stop.
const seen = [_]struct { Stop, []const u8 }{
    // Nothing conflicted, the index is HEAD's, and git built no merge. GitDesk's status says the
    // patch is not applied and names the commit. `git rebase --continue` is refused and changes
    // nothing, and so is GitDesk's continuing; skipping drops the commit and applies the next, in a
    // terminal and in GitDesk.
    .{ .mode_of_deleted, "unmerged:0 index:same threeway:t merge-index:n rebasing:y at:1/2" ++
        " subject:Make a executable status:rebase conflicts:0 not-applied:y patch:Make a executable" ++
        "\n  continue: fails:no-changes waits log:Delete a,Add a" ++
        "\n  skip: ok over log:Add e,Delete a,Add a" ++
        "\n  Git.Continue: fails waits log:Delete a,Add a" ++
        "\n  Git.Skip: ok over log:Add e,Delete a,Add a" },
    // Surprising: git built the merge's index, and still applied nothing.
    .{ .whitespace_config, "unmerged:0 index:same threeway:t merge-index:y rebasing:y at:1/1" ++
        " subject:Change a with a trailing space status:rebase conflicts:0 not-applied:y" ++
        " patch:Change a with a trailing space" ++
        "\n  continue: fails:no-changes waits log:Add z,Add a" ++
        "\n  skip: ok over log:Add z,Add a" ++
        "\n  Git.Continue: fails waits log:Add z,Add a" ++
        "\n  Git.Skip: ok over log:Add z,Add a" },
    .{ .whitespace_option, "unmerged:0 index:same threeway:t merge-index:y rebasing:y at:1/1" ++
        " subject:Change a with a trailing space status:rebase conflicts:0 not-applied:y" ++
        " patch:Change a with a trailing space" ++
        "\n  continue: fails:no-changes waits log:Add z,Add a" ++
        "\n  skip: ok over log:Add z,Add a" ++
        "\n  Git.Continue: fails waits log:Add z,Add a" ++
        "\n  Git.Skip: ok over log:Add z,Add a" },
    // The untracked file is kept by each skip; the commit that added the file is dropped.
    .{ .untracked_in_way, "unmerged:0 index:same threeway:t merge-index:y rebasing:y at:2/2" ++
        " subject:Add x status:rebase conflicts:0 not-applied:y patch:Add x" ++
        "\n  continue: fails:no-changes waits log:Change a on topic,Change a on main,Add a" ++
        "\n  skip: ok over log:Change a on topic,Change a on main,Add a" ++
        "\n  Git.Continue: fails waits log:Change a on topic,Change a on main,Add a" ++
        "\n  Git.Skip: ok over log:Change a on topic,Change a on main,Add a" },
    // As each stop above, to everything read here: the commit resolved to the base's side is
    // skipped by its own action too.
    .{ .resolved_ours, "unmerged:0 index:same threeway:t merge-index:y rebasing:y at:1/1" ++
        " subject:Change a on topic status:rebase conflicts:0 not-applied:y patch:Change a on topic" ++
        "\n  continue: fails:no-changes waits log:Change a on main,Add a" ++
        "\n  skip: ok over log:Change a on main,Add a" ++
        "\n  Git.Continue: fails waits log:Change a on main,Add a" ++
        "\n  Git.Skip: ok over log:Change a on main,Add a" },
};

test "a rebase that applies patches stops at a patch it didn't apply, which skipping drops and continuing doesn't" {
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

test "the untracked file in the way is kept, and the commit that adds it is dropped" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try makeStop(s, .untracked_in_way);
    try s.call(.@"Git.Skip", repo, {});
    try expectEqualStrings("mine\n", try s.read(repo_name ++ "/x.txt"));
    try expectEqualStrings("?? x.txt\n", try s.git(repo_name, &.{ "status", "--porcelain" }));
}

test "skipping a commit not applied fails where a change was added, and continuing commits it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try makeStop(s, .whitespace_config);
    // The commit's change, applied by hand and added: the index differs from HEAD, and a skip would
    // drop it.
    try s.write(repo_name ++ "/a.txt", linesWith("trailing"));
    _ = try s.git(repo_name, &.{ "add", "--", "a.txt" });
    try expect(!(try s.status(repo)).patchNotApplied);
    _ = try s.expectFailure(.@"Git.Skip", repo, {});
    try expectEqualStrings("waits log:Add z,Add a", try after(s));
    try s.call(.@"Git.Continue", repo, {});
    try expectEqualStrings("over log:Change a with a trailing space,Add z,Add a", try after(s));
}

test "a skip whose next commit stops too exits non-zero, and the place is the next commit" {
    // `git rebase --apply --whitespace=error` stops at a first commit it doesn't apply; skipped,
    // the next one stops: one not applied either, or one that conflicts. git exits non-zero, and
    // `next` names the second commit
    // (docs/adr/0187-a-skip-or-a-continue-that-stops-at-the-next-step-has-succeeded.md).
    const Next = enum { not_applied, conflicts };
    const cases = [_]struct { Next, []const u8 }{
        .{ .not_applied, "exit:1 at:2 unmerged:0 not-applied:y patch:Add e with a trailing space" },
        .{ .conflicts, "exit:1 at:2 unmerged:2 not-applied:n patch:Add z on topic" },
    };
    for (cases) |case| {
        const next, const expected = case;
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try prepare(s);
        try s.commitFile(repo_name, "a.txt", linesWith("trailing "), "Change a with a trailing space");
        switch (next) {
            .not_applied => try s.commitFile(repo_name, "e.txt", "e \n", "Add e with a trailing space"),
            .conflicts => try s.commitFile(repo_name, "z.txt", "topic\n", "Add z on topic"),
        }
        try onMain(s, "z.txt", "z\n", "Add z");
        try s.gitFails(repo_name, &.{ "rebase", "--quiet", "--apply", "--whitespace=error", "main" });
        try expectEqualStrings("1", trimmed(try s.read(folder ++ "/next")));
        const output = try run(s, &.{ "rebase", "--skip" });
        const unmerged = try s.git(repo_name, &.{ "ls-files", "--unmerged" });
        const status = try s.status(repo);
        const got = try s.arena().print("exit:{d} at:{s} unmerged:{d} not-applied:{s} patch:{s}", .{
            output.code,
            trimmed(try s.read(folder ++ "/next")),
            std.mem.count(u8, unmerged, "\n"),
            yesNo(status.patchNotApplied),
            status.patch orelse "-",
        });
        try expectEqualStrings(expected, got);
    }
}

test "GitDesk's skip whose next commit stops too is done, and the status names the next commit" {
    // docs/adr/0187-a-skip-or-a-continue-that-stops-at-the-next-step-has-succeeded.md
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try prepare(s);
    try s.commitFile(repo_name, "a.txt", linesWith("trailing "), "Change a with a trailing space");
    try s.commitFile(repo_name, "z.txt", "topic\n", "Add z on topic");
    try onMain(s, "z.txt", "z\n", "Add z");
    try s.gitFails(repo_name, &.{ "rebase", "--quiet", "--apply", "--whitespace=error", "main" });
    try s.call(.@"Git.Skip", repo, {});
    try expectEqualStrings("2", trimmed(try s.read(folder ++ "/next")));
    const status = try s.status(repo);
    try expectEqualStrings("z.txt", status.conflicts[0].path);
    try expectEqualStrings("Add z on topic", status.patch.?);
}

/// A way a patch of a rebase that applies patches meets the branch rebased onto, which git merges.
const Merged = enum {
    /// `am.threeWay = false`: a rebase falls back to a merge all the same.
    no_three_way_config,
    /// Both change a binary file.
    binary,
    /// The patch renames `a.txt` and changes it; the branch changes it.
    renamed_by_patch,
    /// The patch changes `a.txt`; the branch renames it and changes it.
    renamed_by_branch,
    /// The patch changes `a.txt`; the branch deleted it.
    deleted_by_branch,
    /// The patch deletes `a.txt`; the branch changed it.
    deleted_by_patch,
    /// Both add `n.txt`.
    added_by_both,
};

/// A rebase of `topic` onto main with `git rebase --apply`, the two set up the way `merged`.
fn rebaseMerged(s: *Sandbox, merged: Merged) !void {
    _ = try prepare(s);
    switch (merged) {
        .no_three_way_config => {
            _ = try s.git(repo_name, &.{ "config", "am.threeWay", "false" });
            try s.commitFile(repo_name, "a.txt", linesWith("theirs"), "Change a");
            try onMain(s, "a.txt", linesWith("ours"), "Change a on main");
        },
        .binary => {
            try s.commitFile(repo_name, "b.bin", "b\x00theirs", "Change b");
            try onMain(s, "b.bin", "b\x00ours", "Change b on main");
        },
        .renamed_by_patch => {
            _ = try s.git(repo_name, &.{ "mv", "a.txt", "b.txt" });
            try s.commitFile(repo_name, "b.txt", linesWith("theirs"), "Rename a");
            try onMain(s, "a.txt", linesWith("ours"), "Change a on main");
        },
        .renamed_by_branch => {
            try s.commitFile(repo_name, "a.txt", linesWith("theirs"), "Change a");
            _ = try s.git(repo_name, &.{ "switch", "--quiet", "main" });
            _ = try s.git(repo_name, &.{ "mv", "a.txt", "b.txt" });
            try s.commitFile(repo_name, "b.txt", linesWith("ours"), "Rename a on main");
            _ = try s.git(repo_name, &.{ "switch", "--quiet", "topic" });
        },
        .deleted_by_branch => {
            try s.commitFile(repo_name, "a.txt", linesWith("theirs"), "Change a");
            try onMain(s, "a.txt", null, "Delete a on main");
        },
        .deleted_by_patch => {
            _ = try s.git(repo_name, &.{ "rm", "--quiet", "--", "a.txt" });
            _ = try s.git(repo_name, &.{ "commit", "--quiet", "-m", "Delete a" });
            try onMain(s, "a.txt", linesWith("ours"), "Change a on main");
        },
        .added_by_both => {
            try s.commitFile(repo_name, "n.txt", "theirs\n", "Add n");
            try onMain(s, "n.txt", "ours\n", "Add n on main");
        },
    }
    try s.gitFails(repo_name, &.{ "rebase", "--quiet", "--apply", "main" });
}

test "a patch whose content meets the branch's falls back to a merge, and stops conflicted" {
    for (std.enums.values(Merged)) |merged| {
        const s = try Sandbox.create();
        defer s.destroy();
        try rebaseMerged(s, merged);
        errdefer std.debug.print("{t}\n", .{merged});
        try expectEqualStrings("t\n", try s.read(folder ++ "/threeway"));
        try expect(try s.exists(folder ++ "/patch-merge-index"));
        const status = try s.status(try s.path(repo_name));
        try expectEqual(.rebase, status.operation.?);
        try expectEqual(1, status.conflicts.len);
        try expect(!status.patchNotApplied);
    }
}

test "a change of the mode alone applies to a file the branch changed" {
    // What makes the stop above is the file's deletion: without blobs, the mode is set on any
    // content.
    const s = try Sandbox.create();
    defer s.destroy();
    _ = try prepare(s);
    try makeExecutable(s);
    try onMain(s, "a.txt", linesWith("ours"), "Change a on main");
    _ = try s.git(repo_name, &.{ "rebase", "--quiet", "--apply", "main" });
    try expect(!try s.exists(folder));
    try expectEqualStrings("Make a executable,Change a on main,Add a", try subjects(s));
    try expectEqualStrings(linesWith("ours"), try s.read(repo_name ++ "/a.txt"));
}
