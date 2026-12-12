//! The fake git of the simulation (fake_git/) against real git: each
//! test takes a repository of each through the same effects, as the app core
//! asks for them, and expects the same outcome of both, where the fake models
//! it. Real git runs in a sandbox (sandbox.zig). A test of the fake alone says so: what it holds
//! has no command of git to compare with.

const std = @import("std");
const Allocator = std.mem.Allocator;
const gitdesk_app = @import("gitdesk_app");
const app_lines = gitdesk_app.lines;
const M = gitdesk_app.M;
const fake = @import("gitdesk_world.zig");
const repo_file = @import("fake_git/repository.zig");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const t = sandbox.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectChanges = sandbox.expectChanges;
const expectFiles = sandbox.expectFiles;

const message = sandbox.message;

test {
    // What the fake makes of the text of its files, which has no git of its own to compare with.
    _ = @import("fake_git/text.zig");
}

/// The fake git with one repository of its own, beside those it starts with.
const Fake = struct {
    app: *gitdesk_app.App,
    world: fake.World,
    path: []const u8,
    repo: *fake.Repo,

    fn create() !*Fake {
        const gpa = std.testing.allocator;
        const f = try gpa.create(Fake);
        errdefer gpa.destroy(f);
        f.app = gitdesk_app.App.create(gpa, .every(fake.started));
        errdefer f.app.destroy();
        f.world = try .init(gpa, f.app, null);
        errdefer f.world.deinit();
        f.path = "/fake/work";
        f.repo = try f.world.addRepository(f.path);
        return f;
    }

    fn destroy(f: *Fake) void {
        f.world.deinit();
        f.app.destroy();
        std.testing.allocator.destroy(f);
    }

    fn arena(f: *Fake) Allocator {
        return f.world.arena.allocator();
    }

    fn call(f: *Fake, comptime effect: M.Effect, request: M.RequestOf(effect)) !sandbox.Plain(effect) {
        const result = try f.world.perform(f.arena(), effect, f.path, request);
        // The world's git asks nothing.
        if (comptime M.ResultOf(effect) == t.RemoteEnd) return std.testing.expectEqual(null, result.prompt);
        // A revert or a cherry-pick refused over changes in its way did nothing, as the sandbox tells it.
        if (comptime M.ResultOf(effect) == t.PickEnd) {
            if (result.inTheWay.len != 0) return error.TestInTheWay;
            return;
        }
        return result;
    }

    fn fails(f: *Fake, comptime effect: M.Effect, request: M.RequestOf(effect)) !void {
        try f.failsWith(effect, .@"Git.Failed", request);
    }

    /// `effect` fails as `name`, the error an executor finds.
    fn failsWith(f: *Fake, comptime effect: M.Effect, name: M.Error, request: M.RequestOf(effect)) !void {
        try std.testing.expectError(error.Failed, f.call(effect, request));
        try std.testing.expectEqual(name, f.world.failed_with);
    }

    /// The working tree has `changes`.
    fn change(f: *Fake, changes: []const t.ChangedFile) !void {
        for (changes) |c| try f.repo.changes.append(f.arena(), c);
    }

    /// `changes` are made and committed, as the app core asks for a commit of them.
    fn commit(f: *Fake, summary: []const u8, changes: []const t.ChangedFile) !void {
        try f.change(changes);
        const paths = try f.arena().alloc([]const u8, changes.len);
        for (paths, changes) |*p, c| p.* = c.path;
        try f.call(.@"Git.Add", .{ .paths = paths });
        try f.call(.@"Git.Commit", message(summary));
    }

    fn status(f: *Fake) !t.Status {
        return f.world.status(f.arena(), f.repo);
    }

    fn head(f: *Fake, back: usize) []const u8 {
        return f.world.back(f.repo, back);
    }
};

/// The commit `rev` of git's repository names.
fn revParse(s: *Sandbox, rev: []const u8) ![]const u8 {
    return s.revParse("work", rev);
}

test "the fake locates a folder, a branch and a commit as Git.Locate does in exec_test.zig" {
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    // A file names the repository around its folder; a folder in none is in none.
    const found = try f.call(.@"Git.Locate", .{ .path = "/fake/work/src/x.txt" });
    try expectEqualStrings(f.path, found.top.?);
    try expectEqual(null, found.main);
    try expectEqual(null, (try f.call(.@"Git.Locate", .{ .path = "/fake/workshop" })).top);
    try expect((try f.call(.@"Git.Locate", .{ .path = f.path, .look = .branch, .ref = "main" })).branch);
    try expect(!(try f.call(.@"Git.Locate", .{ .path = f.path, .look = .branch, .ref = "nope" })).branch);
    // A commit of HEAD's history by a short sha, and a revision that names none.
    const back = f.head(1);
    const commit = try f.call(.@"Git.Locate", .{ .path = f.path, .look = .commit, .ref = back[0..7] });
    try expectEqualStrings(back, commit.sha.?);
    try expect(commit.inHead);
    const none = try f.call(.@"Git.Locate", .{ .path = f.path, .look = .commit, .ref = "no-such-thing" });
    try expectEqual(null, none.sha);
}

test "a merge of a file's texts is git's: what each side changed, and its markers where both did" {
    const text = @import("fake_git/text.zig");
    const lines = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n";
    // Base, ours and theirs.
    const cases = [_][3][]const u8{
        // One line each.
        .{ "a\n", "b\n", "c\n" },
        // Lines next to each other conflict; one between them doesn't.
        .{ lines, "1\nB\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n", "1\n2\nC\n4\n5\n6\n7\n8\n9\n10\n11\n12\n" },
        .{ lines, "1\nB\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n", "1\n2\n3\nD\n5\n6\n7\n8\n9\n10\n11\n12\n" },
        // Two conflicts three lines apart are one, and four lines apart two.
        .{ lines, "1\nB\n3\n4\n5\nF\n7\n8\n9\n10\n11\n12\n", "1\nb\n3\n4\n5\nf\n7\n8\n9\n10\n11\n12\n" },
        .{ lines, "1\nB\n3\n4\n5\n6\nG\n8\n9\n10\n11\n12\n", "1\nb\n3\n4\n5\n6\ng\n8\n9\n10\n11\n12\n" },
        // Both changed lines 2 to 4 alike but the last: only it conflicts.
        .{ lines, "1\nX\nY\nZ\n5\n6\n7\n8\n9\n10\n11\n12\n", "1\nX\nY\nz\n5\n6\n7\n8\n9\n10\n11\n12\n" },
        // Both made the same change, and one more each, far apart.
        .{ lines, "1\nS\n3\n4\n5\n6\n7\n8\n9\nT\n11\n12\n", "S\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\nU\n" },
        // Added on both sides, from no file.
        .{ "", "x\ny\nz\n", "x\nw\nz\n" },
        // Lines added at the end by both, one without a line end.
        .{ "a\nb\n", "a\nb\nc", "a\nb\nd\ne\n" },
        // A side that removed what the other changed.
        .{ lines, "1\n2\n6\n7\n8\n9\n10\n11\n12\n", "1\n2\n3\nfour\n5\n6\n7\n8\n9\n10\n11\n12\n" },
    };
    for (cases, 0..) |case, i| {
        errdefer std.debug.print("case {d}\n", .{i});
        const s = try Sandbox.create();
        defer s.destroy();
        _ = try s.init("work");
        if (case[0].len != 0) try s.commitFile("work", "f.txt", case[0], "Base") else {
            _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Base" });
        }
        _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
        try s.commitFile("work", "f.txt", case[2], "Theirs");
        _ = try s.git("work", &.{ "switch", "--quiet", "main" });
        try s.commitFile("work", "f.txt", case[1], "Ours");
        _ = try s.tryGit("work", &.{ "merge", "--quiet", "--no-edit", "topic" });
        const real = try s.read("work/f.txt");
        const merged = try text.merge(s.arena(), case[0], case[1], case[2], .{ .ours = "HEAD", .theirs = "topic" });
        try std.testing.expectEqualStrings(real, merged.text);
        try expectEqual(text.markers(real), merged.conflicts);
    }
}

test "the files of several commits are those from before the oldest to the newest, by path" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.write("work/b.txt", "b, changed\n");
    try s.write("work/a.txt", "a\n");
    _ = try s.git("work", &.{ "add", "--all" });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Add a, change b" });
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    _ = try s.git("work", &.{ "rm", "--quiet", "c.txt" });
    try s.write("work/a.txt", "a, changed\n");
    _ = try s.git("work", &.{ "commit", "--quiet", "--all", "-m", "Delete c, change a" });
    const real = [_][]const u8{ try revParse(s, "HEAD"), try revParse(s, "HEAD~1"), try revParse(s, "HEAD~2") };

    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    try f.commit("Add a, change b", &.{ .{ .path = "b.txt", .kind = .modified }, .{ .path = "a.txt", .kind = .new } });
    try f.commit("Add c", &.{.{ .path = "c.txt", .kind = .new }});
    try f.commit("Delete c, change a", &.{
        .{ .path = "c.txt", .kind = .deleted },
        .{ .path = "a.txt", .kind = .modified },
    });
    const faked = [_][]const u8{ f.head(0), f.head(1), f.head(2) };

    const Case = struct { span: [2]usize, files: []const t.ChangedFile };
    const cases = [_]Case{
        // c.txt is added and deleted between them: it is absent.
        .{ .span = .{ 0, 3 }, .files = &.{
            .{ .path = "a.txt", .kind = .new },
            .{ .path = "b.txt", .kind = .modified },
        } },
        .{ .span = .{ 1, 3 }, .files = &.{
            .{ .path = "a.txt", .kind = .new },
            .{ .path = "b.txt", .kind = .modified },
            .{ .path = "c.txt", .kind = .new },
        } },
        .{ .span = .{ 0, 1 }, .files = &.{
            .{ .path = "a.txt", .kind = .modified },
            .{ .path = "c.txt", .kind = .deleted },
        } },
    };
    for (cases) |case| {
        const shas = real[case.span[0]..case.span[1]];
        const of_real = try s.call(.@"Git.Diff", repo, .{ .extent = .{ .plain = .{ .commits = .{ .shas = shas } } } });
        try expectFiles(case.files, of_real.files);
        const fake_shas = faked[case.span[0]..case.span[1]];
        const of_fake = try f.call(.@"Git.Diff", .{ .extent = .{ .plain = .{
            .commits = .{ .shas = fake_shas },
        } } });
        try expectFiles(case.files, of_fake.files);
    }
}

/// A repository of git's and one of the fake's, taken through the same effects.
const Both = struct {
    s: *Sandbox,
    repo: []const u8,
    f: *Fake,

    fn init(s: *Sandbox) !Both {
        const repo = try s.init("work");
        _ = try s.git("work", &.{ "commit", "--quiet", "--allow-empty", "-m", "Initial commit" });
        return .{ .s = s, .repo = repo, .f = try Fake.create() };
    }

    fn deinit(b: *Both) void {
        b.f.destroy();
    }

    /// Runs `effect` on both sides, git's with `real` and the fake's with `faked`, and expects
    /// both to succeed or both to fail. Whether they succeeded.
    fn runEach(b: *Both, comptime effect: M.Effect, real: M.RequestOf(effect), faked: M.RequestOf(effect)) !bool {
        // A revert or a cherry-pick refused over changes in its way did nothing, as one that failed.
        const real_ok = if (b.s.call(effect, b.repo, real)) |_| true else |e| refused: {
            const err: anyerror = e;
            break :refused if (err == error.OpFailed or err == error.TestInTheWay) false else return e;
        };
        const fake_ok = if (b.f.call(effect, faked)) |_| true else |e| refused: {
            const err: anyerror = e;
            break :refused if (err == error.Failed or err == error.TestInTheWay) false else return e;
        };
        std.testing.expectEqual(real_ok, fake_ok) catch |e| {
            std.debug.print("{t}: git {s}, the fake {s}: {s}\n", .{
                effect,
                if (real_ok) "succeeded" else "failed",
                if (fake_ok) "succeeded" else "failed",
                b.f.world.cause,
            });
            return e;
        };
        return real_ok;
    }

    fn run(b: *Both, comptime effect: M.Effect, request: M.RequestOf(effect)) !bool {
        return b.runEach(effect, request, request);
    }

    /// `path` holds `text`, added and committed as `summary` on both sides.
    fn commit(b: *Both, path: []const u8, text: []const u8, summary: []const u8) !void {
        try expect(try b.run(.@"File.Write", .{ .path = path, .text = text }));
        try expect(try b.run(.@"Git.Add", .{ .paths = &.{path} }));
        try expect(try b.run(.@"Git.Commit", message(summary)));
    }

    /// The commit `name` names on each side.
    fn shas(b: *Both, name: []const u8) ![2][]const u8 {
        const fake_sha = repo_file.refIn(b.f.repo.git.branches.items, name) orelse b.f.head(0);
        return .{ try b.s.revParse("work", name), fake_sha };
    }

    /// Expects both sides to say the same of the repository: what waits, its conflicts and
    /// changes, the newest commits, and what `f.txt` holds, the shas its markers name left out.
    fn agree(b: *Both) !void {
        const a = b.s.arena();
        const real = try b.s.status(b.repo);
        const faked = try b.f.status();
        const real_text = b.s.read("work/f.txt") catch "(none)";
        const fake_text = try b.f.world.workingText(a, b.f.repo, "f.txt") orelse "(none)";
        try std.testing.expectEqualStrings(
            try saidOf(a, real, try withoutShas(a, real_text)),
            try saidOf(a, faked, try withoutShas(a, fake_text)),
        );
        // The diff of `f.txt` where it is a change, conflicted too.
        const changed = for (real.changes) |c| {
            if (std.mem.eql(u8, c.path, "f.txt")) break true;
        } else false;
        if (!changed) return;
        const request: t.DiffRequest = .{ .extent = .{ .plain = .{ .working = .{ .path = "f.txt" } } } };
        try std.testing.expectEqualStrings(
            try withoutShas(a, try linesOf(a, try b.s.call(.@"Git.Diff", b.repo, request))),
            try withoutShas(a, try linesOf(a, try b.f.call(.@"Git.Diff", request))),
        );
    }

    /// Expects both sides to agree, and to say the same of the series that waits.
    fn agreeOnSeries(b: *Both) !void {
        try b.agree();
        const a = b.s.arena();
        try std.testing.expectEqualStrings(
            try seriesState(a, try b.s.status(b.repo)),
            try seriesState(a, try b.f.status()),
        );
        const real = try b.s.status(b.repo);
        const faked = try b.f.status();
        try std.testing.expectEqualStrings(real.patch orelse "-", faked.patch orelse "-");
    }

    fn linesOf(a: Allocator, diff: t.LoadedDiff) ![]const u8 {
        var out: std.Io.Writer.Allocating = .init(a);
        for (diff.hunks) |hunk| {
            try out.writer.print("{s}\n", .{hunk.header});
            for (hunk.lines) |line| try out.writer.print("{t} {s}\n", .{ line.kind, line.text });
        }
        return out.written();
    }

    fn saidOf(a: Allocator, st: t.Status, text: []const u8) ![]const u8 {
        var out: std.Io.Writer.Allocating = .init(a);
        const w = &out.writer;
        try w.print("{t} {s} {?t} rebased {?s}\nconflicts:", .{ st.tip, st.branch, st.operation, st.rebasedBranch });
        for (st.conflicts) |c| try w.print(" {s} {t}/{t} {?d}", .{ c.path, c.head, c.incoming, c.marked });
        try w.writeAll("\nresolved:");
        for (st.resolved) |path| try w.print(" {s}", .{path});
        try w.writeAll("\nchanges:");
        const changes = try a.dupe(t.Change, st.changes);
        std.mem.sort(t.Change, changes, {}, struct {
            fn less(_: void, x: t.Change, y: t.Change) bool {
                return std.mem.lessThan(u8, x.path, y.path);
            }
        }.less);
        for (changes) |c| try w.print(" {t} {s}", .{ c.kind, c.path });
        try w.writeAll("\ncommits:");
        // The newest three: commits of one second on two branches are listed in no order the
        // two hold alike.
        for (st.commits[0..@min(3, st.commits.len)]) |c| try w.print(" {s};", .{c.summary});
        try w.print("\nf.txt:\n{s}", .{text});
        return out.written();
    }
};

/// `text` with each run of seven or more hexadecimal digits said as `<sha>`.
fn withoutShas(a: Allocator, text: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < text.len) {
        var j = i;
        while (j < text.len and std.ascii.isHex(text[j])) j += 1;
        if (j - i >= 7) {
            try out.appendSlice(a, "<sha>");
            i = j;
        } else if (j > i) {
            try out.appendSlice(a, text[i..j]);
            i = j;
        } else {
            try out.append(a, text[i]);
            i += 1;
        }
    }
    return out.items;
}

/// The twelve lines of `f.txt`, its second line `second`.
fn twelve(a: Allocator, second: []const u8) ![]const u8 {
    return a.print("1\n{s}\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n", .{second});
}

test "a merge, a pick and a revert run while a rebase or a `git am` waits, and a switch doesn't" {
    // Surprising: git keeps no `MERGE_HEAD`, `CHERRY_PICK_HEAD` or `REVERT_HEAD` while a rebase or
    // a `git am` waits, which is what a merge, a pick and a revert refuse to start beside; a
    // switch refuses whatever waits. A pick on another branch switches first.
    const Waits = enum { rebase, am };
    const Command = enum { merge, cherry_pick, revert, switch_branch };
    for (std.enums.values(Waits)) |waits| for (std.enums.values(Command)) |command| {
        errdefer std.debug.print("{t} while a {t} waits\n", .{ command, waits });
        const s = try Sandbox.create();
        defer s.destroy();
        var b = try Both.init(s);
        defer b.deinit();
        try b.commit("f.txt", "f\n", "Base");
        try expect(try b.run(.@"Git.Branch", .{ .name = "side", .from = null }));
        try expect(try b.run(.@"Git.Switch", .{ .branch = "side" }));
        try b.commit("s.txt", "s\n", "Side");
        try expect(try b.run(.@"Git.Switch", .{ .branch = "main" }));
        try b.commit("g.txt", "g\n", "Main");
        switch (waits) {
            // Stopped at an `edit` step of the newest commit.
            .rebase => {
                const out = try s.gitOutput("work", &.{
                    "-c",            "sequence.editor=sed -i.bak -e 1s/^pick/edit/",
                    "rebase",        "--quiet",
                    "--interactive", "HEAD~1",
                });
                try expectEqual(0, out.code);
                try b.f.world.stopToEdit(b.f.repo, 0);
            },
            .am => try amNotApplied(&b),
        }
        try b.agree();
        const side = try b.shas("side");
        const main = try b.shas("main");
        _ = switch (command) {
            .merge => try b.run(.@"Git.Merge", .{ .branch = "side", .strategy = .merge }),
            .cherry_pick => try b.runEach(
                .@"Git.CherryPick",
                .{ .shas = &.{side[0]}, .branch = "main" },
                .{ .shas = &.{side[1]}, .branch = "main" },
            ),
            .revert => try b.runEach(.@"Git.Revert", .{ .sha = main[0] }, .{ .sha = main[1] }),
            .switch_branch => try b.run(.@"Git.Switch", .{ .branch = "side" }),
        };
        try b.agree();
    };
}

/// A `git am` of one patch, which changes a file no repository has, run on git's side, and the
/// fake's stopped where git's does: at the patch, not applied.
fn amNotApplied(b: *Both) !void {
    try b.s.write("mail.mbox",
        \\From 0000000000000000000000000000000000000000 Mon Sep 17 00:00:00 2001
        \\From: Grace Hopper <grace@example.com>
        \\Date: Mon, 1 Jan 2024 00:00:00 +0000
        \\Subject: [PATCH] Change absent.txt
        \\
        \\---
        \\
        \\diff --git a/absent.txt b/absent.txt
        \\index 1111111..2222222 100644
        \\--- a/absent.txt
        \\+++ b/absent.txt
        \\@@ -1 +1 @@
        \\-old
        \\+new
        \\--
        \\2.54.0
        \\
        \\
    );
    try b.s.gitFails("work", &.{ "am", "--quiet", try b.s.path("mail.mbox") });
    try b.f.world.stopNotApplied(b.f.repo, .am, "Change absent.txt", &.{});
}

test "a revert or a pick that brings nothing forgets the conflicts resolved, beside a `git am` too" {
    // Surprising: git's revert and cherry-pick merge, and write the index, before they find
    // nothing to commit, which they refuse: the index written holds no conflict resolved before,
    // also where a `git am` waits beside them.
    const Command = enum { revert, cherry_pick };
    for (std.enums.values(Command)) |command| for ([_]bool{ false, true }) |beside_am| {
        errdefer std.debug.print("{t}, beside a git am: {}\n", .{ command, beside_am });
        const s = try Sandbox.create();
        defer s.destroy();
        var b = try Both.init(s);
        defer b.deinit();
        const a = s.arena();
        try b.commit("f.txt", try twelve(a, "2"), "Base");
        try b.commit("g.txt", "g\n", "Add g");
        const added = try b.shas("main");
        try b.commit("g.txt", "g, changed\n", "Change g");
        const changed = try b.shas("main");
        try b.commit("g.txt", "g\n", "Change g back");
        // A stash pop that conflicts in `f.txt`, resolved as HEAD has it.
        try expect(try b.run(.@"File.Write", .{ .path = "f.txt", .text = try twelve(a, "stashed") }));
        _ = try b.run(.@"Git.StashPush", {});
        try b.commit("f.txt", try twelve(a, "ours"), "Ours");
        try expect(!try b.run(.@"Git.StashPop", {}));
        try expect(try b.run(.@"Git.ResolveFile", .{ .path = "f.txt", .choice = .head }));
        if (beside_am) try amNotApplied(&b);
        try b.agree();
        // The change of `g.txt` undone since, or its adding, which HEAD has.
        try expect(!switch (command) {
            .revert => try b.runEach(.@"Git.Revert", .{ .sha = changed[0] }, .{ .sha = changed[1] }),
            .cherry_pick => try b.runEach(
                .@"Git.CherryPick",
                .{ .shas = &.{added[0]}, .branch = "main" },
                .{ .shas = &.{added[1]}, .branch = "main" },
            ),
        });
        try b.agree();
    };
}

test "a checkout keeps a change added that makes a file what the commit has, and refuses one that doesn't" {
    // git takes the index's entry where it is the new commit's, whatever the commit before had.
    const s = try Sandbox.create();
    defer s.destroy();
    var b = try Both.init(s);
    defer b.deinit();
    const a = s.arena();
    try b.commit("f.txt", try twelve(a, "base"), "Base");
    const base = try b.shas("main");
    try b.commit("f.txt", try twelve(a, "second"), "Second");
    try expect(try b.run(.@"File.Write", .{ .path = "f.txt", .text = try twelve(a, "other") }));
    try expect(try b.run(.@"Git.Add", .{ .paths = &.{"f.txt"} }));
    try expect(!try b.runEach(.@"Git.CheckoutDetached", .{ .sha = base[0] }, .{ .sha = base[1] }));
    try b.agree();
    try expect(try b.run(.@"File.Write", .{ .path = "f.txt", .text = try twelve(a, "base") }));
    try expect(try b.run(.@"Git.Add", .{ .paths = &.{"f.txt"} }));
    try b.agree();
    try expect(try b.runEach(.@"Git.CheckoutDetached", .{ .sha = base[0] }, .{ .sha = base[1] }));
    try b.agree();
}

test "a rebase is not continued while a file it tracks has a change not added" {
    // git refuses in words of a conflict, though none is there, whatever stopped the rebase.
    const s = try Sandbox.create();
    defer s.destroy();
    var b = try Both.init(s);
    defer b.deinit();
    const a = s.arena();
    try b.commit("f.txt", try twelve(a, "2"), "Base");
    try b.commit("f.txt", try twelve(a, "first"), "First");
    const first = try b.shas("main");
    try b.commit("f.txt", try twelve(a, "second"), "Second");
    const second = try b.shas("main");
    try expect(!try b.runEach(
        .@"Git.Reorder",
        .{ .shas = &.{second[0]}, .before = first[0] },
        .{ .shas = &.{second[1]}, .before = first[1] },
    ));
    try expect(try b.run(.@"Git.Add", .{ .paths = &.{"f.txt"} }));
    try expect(try b.run(.@"File.Write", .{ .path = "f.txt", .text = try twelve(a, "edited") }));
    try b.agree();
    try expect(!try b.run(.@"Git.Continue", {}));
    try b.agree();
    // Added, it is continued.
    try expect(try b.run(.@"Git.Add", .{ .paths = &.{"f.txt"} }));
    _ = try b.run(.@"Git.Continue", {});
    try b.agree();
}

test "a revert that deletes `.gitignore` leaves nothing out, whether it commits or stops at a conflict" {
    for ([_]bool{ false, true }) |conflicts| {
        errdefer std.debug.print("conflicts: {}\n", .{conflicts});
        const s = try Sandbox.create();
        defer s.destroy();
        var b = try Both.init(s);
        defer b.deinit();
        const a = s.arena();
        try b.commit("f.txt", try twelve(a, "2"), "Base");
        try expect(try b.run(.@"File.Write", .{ .path = ".gitignore", .text = "*.log\n" }));
        try expect(try b.run(.@"File.Write", .{ .path = "f.txt", .text = try twelve(a, "first") }));
        try expect(try b.run(.@"Git.Add", .{ .paths = &.{ ".gitignore", "f.txt" } }));
        try expect(try b.run(.@"Git.Commit", message("Ignore logs")));
        const ignoring = try b.shas("main");
        if (conflicts) try b.commit("f.txt", try twelve(a, "second"), "Second");
        try expect(try b.run(.@"File.Write", .{ .path = "x.log", .text = "log\n" }));
        try b.agree();
        try expectEqual(!conflicts, try b.runEach(.@"Git.Revert", .{ .sha = ignoring[0] }, .{ .sha = ignoring[1] }));
        try b.agree();
    }
}

test "a stash on a branch without a commit fails, with no change too" {
    const s = try Sandbox.create();
    defer s.destroy();
    var b = try Both.init(s);
    defer b.deinit();
    const head = try b.shas("main");
    try expect(try b.runEach(.@"Git.UndoFirstCommit", .{ .sha = head[0] }, .{ .sha = head[1] }));
    try expect(!try b.run(.@"Git.StashPush", {}));
    try b.agree();
}

test "a revert of a revert reapplies the commit, but of one reverted twice" {
    const s = try Sandbox.create();
    defer s.destroy();
    var b = try Both.init(s);
    defer b.deinit();
    try b.commit("f.txt", "f\n", "Change f");
    for (0..2) |_| {
        const head = try b.shas("main");
        try expect(try b.runEach(.@"Git.Revert", .{ .sha = head[0] }, .{ .sha = head[1] }));
        try b.agree();
    }
    try b.commit("g.txt", "g\n", "Revert \"Revert \"Add g\"\"");
    const head = try b.shas("main");
    try expect(try b.runEach(.@"Git.Revert", .{ .sha = head[0] }, .{ .sha = head[1] }));
    try b.agree();
}

test "a commit while a cherry-pick waits at a commit is by that commit's author" {
    const s = try Sandbox.create();
    defer s.destroy();
    var b = try Both.init(s);
    defer b.deinit();
    try b.commit("f.txt", "f\n", "Base");
    try expect(try b.run(.@"Git.Branch", .{ .name = "topic", .from = null }));
    try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
    try b.commit("g.txt", "g\n", "Add g");
    const topic = try b.shas("topic");
    try expect(try b.run(.@"Git.Switch", .{ .branch = "main" }));
    try b.commit("g.txt", "g\n", "Add g too");
    // The pick brings nothing, and waits at the commit.
    try expect(!try b.runEach(
        .@"Git.CherryPick",
        .{ .shas = &.{topic[0]}, .branch = "main" },
        .{ .shas = &.{topic[1]}, .branch = "main" },
    ));
    try b.agree();
    const who: t.Identity = .{ .name = "Ada at work", .email = "ada@work.example" };
    try expect(try b.run(.@"Git.SetLocalConfig", .{ .identity = who }));
    try b.commit("h.txt", "h\n", "Add h");
    try b.agree();
    const real = (try b.s.status(b.repo)).commits[0].author.?;
    const faked = (try b.f.status()).commits[0].author.?;
    try std.testing.expectEqualStrings(real.name, faked.name);
    try std.testing.expect(!std.mem.eql(u8, real.name, who.name));
}

test "a soft reset gives up a pick or a revert that waits, as every reset of no path does" {
    const Command = enum { cherry_pick, revert };
    for (std.enums.values(Command)) |command| {
        errdefer std.debug.print("{t}\n", .{command});
        const s = try Sandbox.create();
        defer s.destroy();
        var b = try Both.init(s);
        defer b.deinit();
        const a = s.arena();
        try b.commit("f.txt", try twelve(a, "2"), "Base");
        try expect(try b.run(.@"Git.Branch", .{ .name = "topic", .from = null }));
        try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
        try b.commit("f.txt", try twelve(a, "theirs"), "Theirs");
        const topic = try b.shas("topic");
        try expect(try b.run(.@"Git.Switch", .{ .branch = "main" }));
        try b.commit("f.txt", try twelve(a, "first"), "First");
        const first = try b.shas("main");
        try b.commit("f.txt", try twelve(a, "second"), "Second");
        try expect(!switch (command) {
            .cherry_pick => try b.runEach(
                .@"Git.CherryPick",
                .{ .shas = &.{topic[0]}, .branch = "main" },
                .{ .shas = &.{topic[1]}, .branch = "main" },
            ),
            .revert => try b.runEach(.@"Git.Revert", .{ .sha = first[0] }, .{ .sha = first[1] }),
        });
        try expect(try b.run(.@"Git.ResolveFile", .{ .path = "f.txt", .choice = .head }));
        try b.agree();
        try expect(try b.run(.@"Git.ResetSoft", {}));
        try b.agree();
    }
}

test "a merge, a pick and a revert stopped beside a `git am` wait once it is continued" {
    // Surprising: git keeps the `MERGE_HEAD`, `CHERRY_PICK_HEAD` or `REVERT_HEAD` of a command that
    // stopped at a conflict while a `git am` waited, and the status names the `git am` first; once
    // that is over by a continue that commits what was added, the command waits, and is continued;
    // a skip or an abort, which reset the index, give it up with the `git am`.
    const Command = enum { merge, cherry_pick, revert };
    const End = enum { commit, skip, abort };
    for (std.enums.values(Command)) |command| for (std.enums.values(End)) |end| {
        errdefer std.debug.print("{t}, the git am ended by {t}\n", .{ command, end });
        const s = try Sandbox.create();
        defer s.destroy();
        // git's commits are of one second, as the fake's are: the log lists those after a merge
        // in the order it reached them, on both sides, whatever the clock.
        for ([_]*std.process.Environ.Map{ &s.executors.shared.git.env, &s.harness_env }) |env| {
            try env.put("GIT_AUTHOR_DATE", "1794920580 +0100");
            try env.put("GIT_COMMITTER_DATE", "1794920580 +0100");
        }
        var b = try Both.init(s);
        defer b.deinit();
        const a = s.arena();
        try b.commit("f.txt", try twelve(a, "2"), "Base");
        try expect(try b.run(.@"Git.Branch", .{ .name = "topic", .from = null }));
        try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
        try b.commit("f.txt", try twelve(a, "theirs"), "Theirs");
        const topic = try b.shas("topic");
        try expect(try b.run(.@"Git.Switch", .{ .branch = "main" }));
        try b.commit("f.txt", try twelve(a, "first"), "First");
        const first = try b.shas("main");
        try b.commit("f.txt", try twelve(a, "second"), "Second");
        try amNotApplied(&b);
        try expect(!switch (command) {
            .merge => try b.run(.@"Git.Merge", .{ .branch = "topic", .strategy = .merge }),
            .cherry_pick => try b.runEach(
                .@"Git.CherryPick",
                .{ .shas = &.{topic[0]}, .branch = "main" },
                .{ .shas = &.{topic[1]}, .branch = "main" },
            ),
            .revert => try b.runEach(.@"Git.Revert", .{ .sha = first[0] }, .{ .sha = first[1] }),
        });
        try b.agree();
        // Added as it is, for the continue to commit; or resolved as HEAD has it, so that the index
        // holds what HEAD has, as a skip asks.
        if (end == .commit)
            try expect(try b.run(.@"Git.Add", .{ .paths = &.{"f.txt"} }))
        else
            try expect(try b.run(.@"Git.ResolveFile", .{ .path = "f.txt", .choice = .head }));
        try b.agree();
        _ = switch (end) {
            .commit => try b.run(.@"Git.Continue", {}),
            .skip => try b.run(.@"Git.Skip", {}),
            .abort => try b.run(.@"Git.Abort", {}),
        };
        try b.agree();
        _ = try b.run(.@"Git.Continue", {});
        try b.agree();
    };
}

test "a pick that brings nothing beside a `git am` keeps its commit, and a merge is refused then" {
    // git writes `CHERRY_PICK_HEAD` before it finds nothing to commit, beside a `git am` too, and a
    // merge refuses to start beside it.
    const s = try Sandbox.create();
    defer s.destroy();
    var b = try Both.init(s);
    defer b.deinit();
    try b.commit("f.txt", "f\n", "Base");
    try expect(try b.run(.@"Git.Branch", .{ .name = "topic", .from = null }));
    try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
    try b.commit("g.txt", "g\n", "Add g");
    const topic = try b.shas("topic");
    try b.commit("h.txt", "h\n", "Add h");
    try expect(try b.run(.@"Git.Switch", .{ .branch = "main" }));
    try b.commit("g.txt", "g\n", "Add g too");
    try amNotApplied(&b);
    try expect(!try b.runEach(
        .@"Git.CherryPick",
        .{ .shas = &.{topic[0]}, .branch = "main" },
        .{ .shas = &.{topic[1]}, .branch = "main" },
    ));
    try b.agree();
    try expect(!try b.run(.@"Git.Merge", .{ .branch = "topic", .strategy = .merge }));
    try b.agree();
}

test "a merge, a pick, a revert, a rebase, a reorder and a stash pop stop at a conflict as git does" {
    const Case = enum { merge, squash_merge, cherry_pick, revert, rebase, reorder, stash_pop };
    for (std.enums.values(Case)) |case| {
        errdefer std.debug.print("{t}\n", .{case});
        const s = try Sandbox.create();
        defer s.destroy();
        var b = try Both.init(s);
        defer b.deinit();
        const a = s.arena();
        try b.commit("f.txt", try twelve(a, "2"), "Base");
        try b.commit("g.txt", "g\n", "Add g");
        switch (case) {
            .merge, .squash_merge, .cherry_pick, .rebase => {
                try expect(try b.run(.@"Git.Branch", .{ .name = "topic", .from = null }));
                try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
                try b.commit("g.txt", "g, theirs\n", "Change g");
                try b.commit("f.txt", try twelve(a, "theirs"), "Theirs");
                try expect(try b.run(.@"Git.Switch", .{ .branch = "main" }));
                try b.commit("f.txt", try twelve(a, "ours"), "Ours");
                const topic = try b.shas("topic");
                try expect(!switch (case) {
                    .merge => try b.run(.@"Git.Merge", .{ .branch = "topic", .strategy = .merge }),
                    .squash_merge => try b.run(.@"Git.Merge", .{ .branch = "topic", .strategy = .squash }),
                    .cherry_pick => try b.runEach(
                        .@"Git.CherryPick",
                        .{ .shas = &.{topic[0]}, .branch = "main" },
                        .{ .shas = &.{topic[1]}, .branch = "main" },
                    ),
                    else => rebase: {
                        try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
                        break :rebase try b.run(.@"Git.Rebase", .{ .branch = "main" });
                    },
                });
            },
            .revert, .reorder => {
                try b.commit("f.txt", try twelve(a, "first"), "First");
                const first = try b.shas("main");
                try b.commit("f.txt", try twelve(a, "second"), "Second");
                const second = try b.shas("main");
                try expect(!switch (case) {
                    .revert => try b.runEach(.@"Git.Revert", .{ .sha = first[0] }, .{ .sha = first[1] }),
                    else => try b.runEach(
                        .@"Git.Reorder",
                        .{ .shas = &.{second[0]}, .before = first[0] },
                        .{ .shas = &.{second[1]}, .before = first[1] },
                    ),
                });
            },
            .stash_pop => {
                try expect(try b.run(.@"File.Write", .{ .path = "f.txt", .text = try twelve(a, "stashed") }));
                try expect(try b.run(.@"File.Write", .{ .path = "g.txt", .text = "g, stashed\n" }));
                _ = try b.run(.@"Git.StashPush", {});
                try b.commit("f.txt", try twelve(a, "ours"), "Ours");
                try expect(!try b.run(.@"Git.StashPop", {}));
            },
        }
        try b.agree();
        // Resolved as the file is, and continued.
        try expect(try b.run(.@"Git.Add", .{ .paths = &.{"f.txt"} }));
        try b.agree();
        if (case != .stash_pop) _ = try b.run(.@"Git.Continue", {});
        try b.agree();
    }
}

/// Gives both sides a `prepare-commit-msg` hook that refuses a message holding `word`, or none. It
/// reads the message without git's comments, which name the commits around it in a rebase.
fn hookOf(b: *Both, word: ?[]const u8) !void {
    const file = "work/.git/hooks/prepare-commit-msg";
    if (word) |refused| {
        try b.s.writeScript(file, try b.s.arena().print(
            "grep -v '^#' \"$1\" | grep -q '{s}' && {{ echo '{s}' >&2; exit 1; }}\nexit 0",
            .{ refused, repo_file.hook_refused },
        ));
    } else try b.s.remove(file);
    b.f.repo.git.hook_refuses = word;
}

/// Whether the git of `s` puts the pick of a rebase whose commit a hook refused back on its list of
/// steps, as git before 2.56 does (git's commit 18f5750beb, "sequencer: never reschedule on failed
/// commit").
fn reschedulesRefusedPick(s: *Sandbox) !bool {
    const said = try s.git("work", &.{"version"});
    const version = sandbox.exec.git.parseVersion(said) orelse return error.TestUnexpectedResult;
    return version.order(.{ .major = 2, .minor = 56, .patch = 0 }) == .lt;
}

test "a commit a hook refuses: of a commit, a merge, a pick, a rebase and a revert, and one a continue picks" {
    // git runs `prepare-commit-msg` for each commit it makes with a message, but of `git am`. A
    // merge refused waits with what it merged added; a pick or a rebase waits at the commit with its
    // changes added and nothing conflicted; a revert of one, which writes no `REVERT_HEAD`, leaves
    // its changes added and nothing waiting. A continue whose commit is refused changes nothing.
    // The hook let go of, the continue goes on.
    const Case = enum { commit, merge, cherry_pick, rebase, revert, pick_continued, rebase_continued };
    for (std.enums.values(Case)) |case| {
        errdefer std.debug.print("{t}\n", .{case});
        const s = try Sandbox.create();
        defer s.destroy();
        var b = try Both.init(s);
        defer b.deinit();
        const a = s.arena();
        try b.commit("f.txt", try twelve(a, "2"), "Base");
        // The branch `topic` with two commits, the second of `t.txt`, and main with one of its own,
        // which changes `f.txt` where the first of topic does for the cases that continue.
        const continues = case == .pick_continued or case == .rebase_continued;
        try expect(try b.run(.@"Git.Branch", .{ .name = "topic", .from = null }));
        try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
        try b.commit("f.txt", try twelve(a, "theirs"), "Change f");
        const first = try b.shas("topic");
        try b.commit("t.txt", "t\n", "Add t, refused");
        const topic = try b.shas("topic");
        try expect(try b.run(.@"Git.Switch", .{ .branch = "main" }));
        if (continues) try b.commit("f.txt", try twelve(a, "ours"), "Ours") else try b.commit("m.txt", "m\n", "Main");
        const main = try b.shas("main");
        const word = switch (case) {
            .merge => "Merge",
            .revert => "Revert",
            else => "refused",
        };
        if (!continues) try hookOf(&b, word);
        switch (case) {
            .commit => {
                try expect(try b.run(.@"File.Write", .{ .path = "c.txt", .text = "c\n" }));
                try expect(try b.run(.@"Git.Add", .{ .paths = &.{"c.txt"} }));
                try expect(!try b.run(.@"Git.Commit", message("Add c, refused")));
            },
            .merge => try expect(!try b.run(.@"Git.Merge", .{ .branch = "topic", .strategy = .merge })),
            .cherry_pick, .pick_continued => try expect(!try b.runEach(
                .@"Git.CherryPick",
                .{ .shas = &.{ first[0], topic[0] }, .branch = "main" },
                .{ .shas = &.{ first[1], topic[1] }, .branch = "main" },
            )),
            .rebase, .rebase_continued => {
                try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
                try expect(!try b.run(.@"Git.Rebase", .{ .branch = "main" }));
            },
            .revert => try expect(!try b.runEach(.@"Git.Revert", .{ .sha = main[0] }, .{ .sha = main[1] })),
        }
        try b.agree();
        if (continues) {
            // Stopped at the conflict of the first, resolved, and continued: the second is refused.
            try expect(try b.run(.@"Git.ResolveFile", .{ .path = "f.txt", .choice = .incoming }));
            try hookOf(&b, "refused");
            _ = try b.run(.@"Git.Continue", {});
            try b.agree();
        }
        if (case == .commit or case == .revert) continue;
        try expect(!try b.run(.@"Git.Continue", {}));
        try b.agree();
        try hookOf(&b, null);
        // A rebase by git before 2.56 puts the refused pick back on its list and keeps no commit to
        // make of the changes added, as the fake does: it refuses to go on until they are
        // committed. From 2.56 it keeps the pick, and the continue commits them. Committed first,
        // both go on alike.
        if (case == .rebase or case == .rebase_continued) {
            if (try reschedulesRefusedPick(s)) {
                try expect(!try b.run(.@"Git.Continue", {}));
                try b.agree();
            }
            try expect(try b.run(.@"Git.Commit", message("Add t")));
        }
        try expect(try b.run(.@"Git.Continue", {}));
        try b.agree();
    }
}

test "a squash merge's message lists the commits it brings, which a hook refuses, and one without a change makes none" {
    // git's message of a squash merge is its log of the commits squashed, which `prepare-commit-msg`
    // reads: refused for a word of one, the squash waits with its changes added, and a continue
    // commits it once the hook lets it. A squash whose changes HEAD has commits nothing, and waits
    // for nothing.
    for ([_]bool{ false, true }) |brings_nothing| {
        errdefer std.debug.print("brings nothing: {}\n", .{brings_nothing});
        const s = try Sandbox.create();
        defer s.destroy();
        var b = try Both.init(s);
        defer b.deinit();
        try b.commit("f.txt", "f\n", "Base");
        try expect(try b.run(.@"Git.Branch", .{ .name = "topic", .from = null }));
        try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
        try b.commit("g.txt", "g\n", "Change g");
        try expect(try b.run(.@"Git.Switch", .{ .branch = "main" }));
        if (brings_nothing) try b.commit("g.txt", "g\n", "Add g") else try b.commit("m.txt", "m\n", "Main");
        try hookOf(&b, "Change");
        const merged = try b.run(.@"Git.Merge", .{ .branch = "topic", .strategy = .squash });
        try expectEqual(brings_nothing, merged);
        try b.agree();
        if (brings_nothing) continue;
        try expect(!try b.run(.@"Git.Continue", {}));
        try b.agree();
        try hookOf(&b, null);
        try expect(try b.run(.@"Git.Continue", {}));
        try b.agree();
    }
}

test "a rebase by the apply backend stops where git does: at a conflict, and at a patch not applied" {
    // With `rebase.backend = apply`, git's rebase applies each commit as a patch, as
    // `git am --rebasing` does, which falls back to a three-way merge: a patch whose lines
    // conflict stops conflicted, its markers naming the patch by its subject, and continued, the
    // commit keeps its message, which no hook is asked about; one that would overwrite an
    // untracked file stops not applied, with nothing conflicted and the index as HEAD has it,
    // the file resolved before kept, and is skipped (`test/rebase_apply_stop_test.zig`).
    const s = try Sandbox.create();
    defer s.destroy();
    var b = try Both.init(s);
    defer b.deinit();
    const a = s.arena();
    _ = try s.git("work", &.{ "config", "rebase.backend", "apply" });
    b.f.repo.rebase_applies = true;
    try b.commit("f.txt", try twelve(a, "2"), "Base");
    try expect(try b.run(.@"Git.Branch", .{ .name = "topic", .from = null }));
    try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
    try b.commit("f.txt", try twelve(a, "theirs"), "Change f");
    try b.commit("u.txt", "u, theirs\n", "Add u");
    try b.commit("t.txt", "t\n", "Add t");
    try expect(try b.run(.@"Git.Switch", .{ .branch = "main" }));
    try b.commit("f.txt", try twelve(a, "ours"), "Ours");
    try expect(try b.run(.@"Git.Switch", .{ .branch = "topic" }));
    try hookOf(&b, "Change");
    try expect(!try b.run(.@"Git.Rebase", .{ .branch = "main" }));
    try b.agreeOnSeries();
    try expect(try b.run(.@"Git.ResolveFile", .{ .path = "f.txt", .choice = .incoming }));
    try expect(try b.run(.@"File.Write", .{ .path = "u.txt", .text = "u, here\n" }));
    try b.agreeOnSeries();
    _ = try b.run(.@"Git.Continue", {});
    try b.agreeOnSeries();
    _ = try b.run(.@"Git.Skip", {});
    try b.agreeOnSeries();
}

test "the first commit undone leaves its branch without a commit, each file untracked, a deleted one back" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    for ([_][]const u8{ "a.txt", "b.txt", "c.txt" }) |file|
        try s.write(try s.arena().print("work/{s}", .{file}), "x\n");
    const committed = try s.commit(repo, message("First"), &.{ "a.txt", "b.txt", "c.txt" });
    const real_first = committed.commits[0].sha;
    try s.write("work/a.txt", "x\ny\n");
    try s.remove("work/b.txt");
    try s.write("work/d.txt", "d\n");
    try s.call(.@"Git.Add", repo, .{ .paths = &.{"d.txt"} });

    const f = try Fake.create();
    defer f.destroy();
    f.path = "/fake/first";
    f.repo = try f.world.addEmpty(f.path);
    try f.commit("First", &.{
        .{ .path = "a.txt", .kind = .new },
        .{ .path = "b.txt", .kind = .new },
        .{ .path = "c.txt", .kind = .new },
    });
    const fake_first = f.head(0);
    try f.change(&.{ .{ .path = "a.txt", .kind = .modified }, .{ .path = "b.txt", .kind = .deleted } });
    try f.change(&.{.{ .path = "d.txt", .kind = .new }});
    try f.call(.@"Git.Add", .{ .paths = &.{"d.txt"} });

    // A commit other than HEAD is refused, and changes nothing.
    _ = try s.expectFailure(.@"Git.UndoFirstCommit", repo, .{ .sha = "0123456789abcdef0123456789abcdef01234567" });
    try f.fails(.@"Git.UndoFirstCommit", .{ .sha = "0123456789abcdef0123456789abcdef01234567" });

    try s.call(.@"Git.UndoFirstCommit", repo, .{ .sha = real_first });
    try f.call(.@"Git.UndoFirstCommit", .{ .sha = fake_first });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |read| {
        try expectEqual(0, read.totalCommits);
        try expectEqual(0, read.commits.len);
        try expectChanges(&.{
            .{ .path = "a.txt", .kind = .untracked },
            .{ .path = "b.txt", .kind = .untracked },
            .{ .path = "c.txt", .kind = .untracked },
            .{ .path = "d.txt", .kind = .untracked },
        }, read.changes);
    }
    try std.testing.expectEqualStrings((try s.status(repo)).branch, committed.branch);
    try std.testing.expectEqualStrings("main", (try f.status()).branch);
    try std.testing.expectEqualStrings("x\ny\n", try s.read("work/a.txt"));
    try std.testing.expectEqualStrings("x\n", try s.read("work/b.txt"));
    // There is no commit left to undo.
    _ = try s.expectFailure(.@"Git.UndoFirstCommit", repo, .{ .sha = real_first });
    try f.fails(.@"Git.UndoFirstCommit", .{ .sha = fake_first });

    // A commit with a parent is refused, on a detached HEAD too.
    _ = try s.commit(repo, message("First again"), &.{ "a.txt", "b.txt", "c.txt", "d.txt" });
    try s.write("work/e.txt", "e\n");
    const second = try s.commit(repo, message("Second"), &.{"e.txt"});
    try f.call(.@"Git.Add", .{ .paths = &.{} });
    try f.call(.@"Git.Commit", message("First again"));
    try f.commit("Second", &.{.{ .path = "e.txt", .kind = .new }});
    _ = try s.expectFailure(.@"Git.UndoFirstCommit", repo, .{ .sha = second.commits[0].sha });
    try f.fails(.@"Git.UndoFirstCommit", .{ .sha = f.head(0) });
    try s.call(.@"Git.CheckoutDetached", repo, .{ .sha = second.commits[1].sha });
    try f.call(.@"Git.CheckoutDetached", .{ .sha = f.head(1) });
    _ = try s.expectFailure(.@"Git.UndoFirstCommit", repo, .{ .sha = second.commits[1].sha });
    try f.fails(.@"Git.UndoFirstCommit", .{ .sha = f.head(0) });
    try expectEqual(1, (try s.status(repo)).totalCommits);
    try expectEqual(1, (try f.status()).totalCommits);
}

test "an undo of a first commit beside another git's lock deletes the ref, unless a file is to be put back" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("work/a.txt", "a\n");
    try s.write("work/b.txt", "b\n");
    const real = (try s.commit(repo, message("First"), &.{ "a.txt", "b.txt" })).commits[0].sha;
    const f = try Fake.create();
    defer f.destroy();
    f.path = "/fake/first";
    f.repo = try f.world.addEmpty(f.path);
    try f.commit("First", &.{ .{ .path = "a.txt", .kind = .new }, .{ .path = "b.txt", .kind = .new } });
    const faked = f.head(0);
    try s.write("work/.git/index.lock", "");
    f.repo.locked = true;
    const locked: M.Error = .@"Repository.Locked";

    // A file deleted is put back first, which the lock refuses: nothing changes.
    try s.remove("work/b.txt");
    try f.change(&.{.{ .path = "b.txt", .kind = .deleted }});
    _ = try s.expectError(.@"Git.UndoFirstCommit", locked, repo, .{ .sha = real });
    try f.failsWith(.@"Git.UndoFirstCommit", locked, .{ .sha = faked });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |read| {
        try expectEqual(1, read.totalCommits);
        try expectChanges(&.{.{ .path = "b.txt", .kind = .deleted }}, read.changes);
    }

    // With none, the ref goes, and the index the lock keeps holds the files of the commit.
    try s.write("work/b.txt", "b\n");
    _ = f.repo.changes.orderedRemove(0);
    _ = try s.expectError(.@"Git.UndoFirstCommit", locked, repo, .{ .sha = real });
    try f.failsWith(.@"Git.UndoFirstCommit", locked, .{ .sha = faked });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |read| {
        try expectEqual(0, read.totalCommits);
        try expectChanges(&.{
            .{ .path = "a.txt", .kind = .added },
            .{ .path = "b.txt", .kind = .added },
        }, read.changes);
    }
}

test "a branch's stash gives its place to a new one, lists its tracked files first, and a drop without one drops none" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    const f = try Fake.create();
    defer f.destroy();

    try s.write("work/b.txt", "first\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try f.change(&.{.{ .path = "b.txt", .kind = .modified }});
    try expect((try f.call(.@"Git.StashPush", {})).stashed);

    // An untracked file whose path comes first is listed after the tracked one.
    try s.write("work/b.txt", "second\n");
    try s.write("work/a.txt", "a\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try f.change(&.{ .{ .path = "a.txt", .kind = .new }, .{ .path = "b.txt", .kind = .modified } });
    try expect((try f.call(.@"Git.StashPush", {})).stashed);
    const listed: []const t.ChangedFile = &.{
        .{ .path = "b.txt", .kind = .modified },
        .{ .path = "a.txt", .kind = .new },
    };
    try expectFiles(listed, (try s.status(repo)).stashFiles);
    try expectFiles(listed, (try f.status()).stashFiles);
    // The second took the first's place (ADR 0247).
    try expectEqual(1, std.mem.count(u8, try s.git("work", &.{ "stash", "list" }), "\n"));
    try expectEqual(1, f.repo.git.stashes.items.len);

    // A pop brings it back, and leaves none.
    try s.call(.@"Git.StashPop", repo, {});
    try f.call(.@"Git.StashPop", {});
    try expect(!(try s.status(repo)).stash);
    try expect(!(try f.status()).stash);
    // A drop without one drops nothing, as GitHub Desktop's does where no stash matches.
    try s.call(.@"Git.StashDrop", repo, {});
    try f.call(.@"Git.StashDrop", {});
    try expect(!(try s.status(repo)).stash);
    try expect(!(try f.status()).stash);
    _ = try s.expectFailure(.@"Git.StashPop", repo, {});
    try f.fails(.@"Git.StashPop", {});
    // Without a stash, the diff of a file of it fails too.
    const of_stash: M.RequestOf(.@"Git.Diff") = .{ .extent = .{ .plain = .{ .stash = .{ .path = "b.txt" } } } };
    _ = try s.expectFailure(.@"Git.Diff", repo, of_stash);
    try f.fails(.@"Git.Diff", of_stash);
}

test "a stash of some files leaves the others, and its file is brought back with the stash kept" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    try f.commit("Add c", &.{.{ .path = "c.txt", .kind = .new }});

    try s.write("work/b.txt", "changed\n");
    try s.write("work/c.txt", "changed\n");
    try s.write("work/a.txt", "a\n");
    try f.change(&.{
        .{ .path = "a.txt", .kind = .new },
        .{ .path = "b.txt", .kind = .modified },
        .{ .path = "c.txt", .kind = .modified },
    });
    const some: []const []const u8 = &.{ "c.txt", "a.txt" };
    try expect((try s.call(.@"Git.StashFiles", repo, .{ .paths = some })).stashed);
    try expect((try f.call(.@"Git.StashFiles", .{ .paths = some })).stashed);
    for ([_]t.Status{ try s.status(repo), try f.status() }) |stashed| {
        try expectFiles(&.{
            .{ .path = "c.txt", .kind = .modified },
            .{ .path = "a.txt", .kind = .new },
        }, stashed.stashFiles);
        try expectEqual(1, stashed.changes.len);
        try std.testing.expectEqualStrings("b.txt", stashed.changes[0].path);
    }
    // A file of no change makes none, and so does one git doesn't know.
    try s.call(.@"Git.ResetHard", repo, {});
    try f.call(.@"Git.ResetHard", {});
    try expect(!(try s.call(.@"Git.StashFiles", repo, .{ .paths = &.{"b.txt"} })).stashed);
    try expect(!(try f.call(.@"Git.StashFiles", .{ .paths = &.{"b.txt"} })).stashed);
    try expect(!(try s.call(.@"Git.StashFiles", repo, .{ .paths = &.{"missing.txt"} })).stashed);
    try expect(!(try f.call(.@"Git.StashFiles", .{ .paths = &.{"missing.txt"} })).stashed);

    // Brought back, the stash stays; a second time, the file is in the way, and a file the stash
    // doesn't hold is refused.
    try s.call(.@"Git.StashRestoreFile", repo, .{ .path = "a.txt" });
    try f.call(.@"Git.StashRestoreFile", .{ .path = "a.txt" });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |restored| {
        try expect(restored.stash);
        try expectEqual(1, restored.changes.len);
        try std.testing.expectEqualStrings("a.txt", restored.changes[0].path);
    }
    _ = try s.expectFailure(.@"Git.StashRestoreFile", repo, .{ .path = "a.txt" });
    try f.fails(.@"Git.StashRestoreFile", .{ .path = "a.txt" });
    _ = try s.expectFailure(.@"Git.StashRestoreFile", repo, .{ .path = "b.txt" });
    try f.fails(.@"Git.StashRestoreFile", .{ .path = "b.txt" });
}

test "a stash is of its branch: a rename takes it along, another branch has none, a detached HEAD makes none" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});

    try s.write("work/b.txt", "stashed\n");
    try expect((try s.call(.@"Git.StashPush", repo, {})).stashed);
    try f.change(&.{.{ .path = "b.txt", .kind = .modified }});
    try expect((try f.call(.@"Git.StashPush", {})).stashed);
    try s.call(.@"Git.BranchRename", repo, .{ .branch = "main", .name = "trunk" });
    try f.call(.@"Git.BranchRename", .{ .branch = "main", .name = "trunk" });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |renamed| {
        try std.testing.expectEqualStrings("trunk", renamed.branch);
        try expect(renamed.stash);
        try expectFiles(&.{.{ .path = "b.txt", .kind = .modified }}, renamed.stashFiles);
    }

    try s.call(.@"Git.Branch", repo, .{ .name = "topic", .from = null });
    try f.call(.@"Git.Branch", .{ .name = "topic", .from = null });
    try s.call(.@"Git.Switch", repo, .{ .branch = "topic" });
    try f.call(.@"Git.Switch", .{ .branch = "topic" });
    try expect(!(try s.status(repo)).stash);
    try expect(!(try f.status()).stash);
    // trunk's stash is no stash of topic's: a drop on topic leaves it.
    try s.call(.@"Git.StashDrop", repo, {});
    try f.call(.@"Git.StashDrop", {});
    try expectEqual(1, f.repo.git.stashes.items.len);
    try expectEqual(1, std.mem.count(u8, try s.git("work", &.{ "stash", "list" }), "\n"));

    const tip = (try s.status(repo)).commits[0].sha;
    try s.call(.@"Git.CheckoutDetached", repo, .{ .sha = tip });
    try f.call(.@"Git.CheckoutDetached", .{ .sha = f.head(0) });
    try s.write("work/b.txt", "detached\n");
    try f.change(&.{.{ .path = "b.txt", .kind = .modified }});
    _ = try s.expectFailure(.@"Git.StashPush", repo, {});
    try f.fails(.@"Git.StashPush", {});
    try expect(!(try s.status(repo)).stash);
    try expect(!(try f.status()).stash);
}

test "deleting a tag that is not there fails once the others are deleted" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    const f = try Fake.create();
    defer f.destroy();

    try s.call(.@"Git.Tag", repo, .{ .name = "v1", .sha = try revParse(s, "HEAD") });
    try f.call(.@"Git.Tag", .{ .name = "v1", .sha = f.head(0) });
    const tags: []const []const u8 = &.{ "v1", "v2" };
    _ = try s.expectFailure(.@"Git.TagDelete", repo, .{ .tags = tags });
    try f.fails(.@"Git.TagDelete", .{ .tags = tags });
    try expectEqual(0, (try s.status(repo)).commits[0].tags.len);
    try expectEqual(0, (try f.status()).commits[0].tags.len);
}

test "the repository settings read back what they set, and origin removed is no remote" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const f = try Fake.create();
    defer f.destroy();
    const url = "https://example.com/ada/demo.git";
    const who: t.Identity = .{ .name = "Ada at work", .email = "ada@work.example" };

    try expectEqual(null, (try s.call(.@"Git.RepositorySettings", repo, {})).remoteUrl);
    try expectEqual(null, (try f.call(.@"Git.RepositorySettings", {})).remoteUrl);
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = url });
    try f.call(.@"Git.SetRemote", .{ .remote = "origin", .remoteUrl = url });
    try s.call(.@"Git.SetLocalConfig", repo, .{ .identity = who });
    try f.call(.@"Git.SetLocalConfig", .{ .identity = who });
    try s.call(.@"File.Write", repo, .{ .path = ".gitignore", .text = "*.log\n" });
    try f.call(.@"File.Write", .{ .path = ".gitignore", .text = "*.log\n" });
    const real = try s.call(.@"Git.RepositorySettings", repo, {});
    const faked = try f.call(.@"Git.RepositorySettings", {});
    inline for (.{ real, faked }) |read| {
        try std.testing.expectEqualStrings(url, read.remoteUrl.?);
        try std.testing.expectEqualStrings("*.log\n", read.ignored);
        try std.testing.expectEqualStrings(who.name, read.identity.?.name);
    }
    // A commit has the repository's own identity.
    try s.write("work/a.txt", "a\n");
    _ = try s.commit(repo, message("Add a"), &.{"a.txt"});
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try std.testing.expectEqualStrings(who.name, (try s.status(repo)).commits[0].author.?.name);
    try std.testing.expectEqualStrings(who.name, (try f.status()).commits[0].author.?.name);

    try s.call(.@"Git.RemoveRemote", repo, .{ .remote = "origin" });
    try f.call(.@"Git.RemoveRemote", .{ .remote = "origin" });
    try expect(!(try s.status(repo)).remote and !(try f.status()).remote);
    _ = try s.expectFailure(.@"Git.RemoveRemote", repo, .{ .remote = "origin" });
    try f.fails(.@"Git.RemoveRemote", .{ .remote = "origin" });

    // Without origin, a branch that tracks none has the first remote by name, whichever was added
    // first.
    for ([_][]const u8{ "upstream", "fork" }) |name| {
        try s.call(.@"Git.SetRemote", repo, .{ .remote = name, .remoteUrl = url });
        try f.call(.@"Git.SetRemote", .{ .remote = name, .remoteUrl = url });
    }
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        try std.testing.expectEqualStrings("fork", st.remoteName.?);
    }
}

test "the issues a repository keeps read the same, none and the example, with those not pushed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const f = try Fake.create();
    defer f.destroy();
    const fake_issues = @import("fake_git/issues.zig");

    try expectSameIssues(try s.call(.@"Git.Issues", repo, {}), try f.call(.@"Git.Issues", {}));
    try s.writeIssues(repo);
    const store = try fake_issues.empty(f.arena(), 0x286);
    var sim = try fake_issues.open(f.arena(), store);
    try fake_issues.writeExample(@import("issuez").GitSim, f.arena(), &sim);
    try sim.commit();
    f.repo.git.issues = store;
    const without_remote = try s.call(.@"Git.Issues", repo, {});
    try expectSameIssues(without_remote, try f.call(.@"Git.Issues", {}));
    // Without a remote, none is counted as not pushed; with one, each of them.
    try expectEqual(0, without_remote.notPushed);
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = try s.path("origin.git") });
    try f.call(.@"Git.SetRemote", .{ .remote = "origin", .remoteUrl = "/fake/origin.git" });
    const with_remote = try s.call(.@"Git.Issues", repo, {});
    try expectSameIssues(with_remote, try f.call(.@"Git.Issues", {}));
    try expectEqual(fake_issues.example_ids.len, with_remote.notPushed);
}

test "a sync of the issues pushes them the same, leaving none to push, and needs a remote" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const f = try Fake.create();
    defer f.destroy();
    const fake_issues = @import("fake_git/issues.zig");
    try bothWithIssues(s, f, repo);
    const no_remote = "the repository has no remote";
    const said = try s.expectFailure(.@"Git.SyncIssues", repo, .{ .branch = "main" });
    try std.testing.expectEqualStrings(no_remote, said);
    try f.fails(.@"Git.SyncIssues", .{ .branch = "main" });
    try std.testing.expectEqualStrings(no_remote, f.world.cause);
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = try s.path("origin.git") });
    try f.call(.@"Git.SetRemote", .{ .remote = "origin", .remoteUrl = "/fake/origin.git" });
    const before = try s.status(repo);
    _ = try s.call(.@"Git.SyncIssues", repo, .{ .branch = "main" });
    _ = try f.call(.@"Git.SyncIssues", .{ .branch = "main" });
    // A sync changes nothing a status reads, no tag, no branch of a remote and no time of a fetch,
    // as the world holds of it (`keepsStatus` of test/fake_git/commands.zig).
    var after = try s.status(repo);
    after.version = before.version;
    try std.testing.expectEqualDeep(before, after);
    const real = try s.call(.@"Git.Issues", repo, {});
    try expectSameIssues(real, try f.call(.@"Git.Issues", {}));
    try expectEqual(0, real.notPushed);
    // The remote keeps each of them.
    const listed = try s.git("", &.{ "ls-remote", try s.path("origin.git"), "refs/issues/*" });
    const kept = f.world.remoteAt("/fake/origin.git").?.issues.?;
    const remote_read = try fake_issues.read(f.arena(), kept, null);
    try expectEqual(std.mem.count(u8, listed, "refs/issues/"), remote_read.issues.len);
}

/// Both repositories keep the issues of the fake's example, the fake's own with its ids drawn from
/// `seed`.
fn bothWithIssues(s: *Sandbox, f: *Fake, repo: []const u8) !void {
    const fake_issues = @import("fake_git/issues.zig");
    try s.writeIssues(repo);
    const store = try fake_issues.empty(f.arena(), 0x286);
    var sim = try fake_issues.open(f.arena(), store);
    try fake_issues.writeExample(@import("issuez").GitSim, f.arena(), &sim);
    try sim.commit();
    f.repo.git.issues = store;
}

/// The id of the milestone `name` of `read`.
fn milestoneNamed(read: t.Issues, name: []const u8) []const u8 {
    for (read.milestones) |m| if (std.mem.eql(u8, m.name, name)) return m.id;
    unreachable;
}

/// `read` without the issue `id`, and that issue.
fn without(a: Allocator, read: t.Issues, id: []const u8) !struct { t.Issues, t.Issue } {
    var rest: std.ArrayList(t.Issue) = .empty;
    var found: ?t.Issue = null;
    for (read.issues) |issue| {
        if (std.mem.eql(u8, issue.id, id)) found = issue else try rest.append(a, issue);
    }
    var out = read;
    out.issues = rest.items;
    return .{ out, found.? };
}

test "a new issue is written the same, but for its id and when, and with no identity fails" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const f = try Fake.create();
    defer f.destroy();
    try bothWithIssues(s, f, repo);
    const ids = @import("fake_git/issues.zig").example_ids;
    const before_real = try s.call(.@"Git.Issues", repo, {});
    const before_fake = try f.call(.@"Git.Issues", {});
    var request: t.NewIssue = .{
        .title = "Rows show their labels",
        .description = "As tokens.\n\nOne per label.",
        .labels = &.{ "design", "ui" },
        .milestone = milestoneNamed(before_real, "1.0"),
        .parent = ids[0],
        .blockedBy = &.{ids[3]},
    };
    const real_made = try s.call(.@"Git.CreateIssue", repo, request);
    request.milestone = milestoneNamed(before_fake, "1.0");
    const fake_made = try f.call(.@"Git.CreateIssue", request);
    const real_rest, const real_new = try without(f.arena(), try s.call(.@"Git.Issues", repo, {}), real_made.id);
    const fake_rest, const fake_new = try without(f.arena(), try f.call(.@"Git.Issues", {}), fake_made.id);
    // The others read the same, with the new label among the labels and the issue in 1.0.
    try expectSameIssues(real_rest, fake_rest);
    try expectEqual(.{ 0, 3 }, .{ real_rest.milestones[1].done, real_rest.milestones[1].total });
    inline for (.{ real_new, fake_new }) |made| {
        try std.testing.expectEqualStrings("Rows show their labels", made.title);
        try std.testing.expectEqualStrings("As tokens.\n\nOne per label.", made.description);
        try std.testing.expectEqual(.open, made.state);
        try std.testing.expectEqualStrings(ids[0], made.parent.?);
        try std.testing.expectEqual(1, made.blockedBy.len);
        try std.testing.expectEqualStrings(ids[3], made.blockedBy[0]);
        try std.testing.expectEqualStrings("Ada Lovelace", made.author.name);
        try std.testing.expectEqualStrings("ada@example.com", made.author.email);
        try std.testing.expectEqual(0, made.comments.len);
    }
    try expectEqualDeepLabels(real_new.labels, fake_new.labels);
    const real_now = try s.call(.@"Git.Issues", repo, {});
    const fake_now = try f.call(.@"Git.Issues", {});
    try expectSameStrings(&.{ "bug", "design", "ui" }, real_now.labels);
    try std.testing.expectEqualStrings("1.0", milestoneName(real_now, real_new.milestone.?));
    try std.testing.expectEqualStrings("1.0", milestoneName(fake_now, fake_new.milestone.?));

    // Where git names no one, the write fails, as a commit does, and writes nothing.
    _ = try s.git("work", &.{ "config", "--unset", "user.name" });
    _ = try s.git("work", &.{ "config", "--unset", "user.email" });
    repo_file.mainOf(f.repo).local_identity = null;
    f.world.identity = null;
    const said = try s.expectFailure(.@"Git.CreateIssue", repo, .{ .title = "By no one" });
    try expect(std.mem.startsWith(u8, said, "Author identity unknown"));
    try f.fails(.@"Git.CreateIssue", .{ .title = "By no one" });
    try expectEqual(real_now.issues.len, (try s.call(.@"Git.Issues", repo, {})).issues.len);
    try expectEqual(fake_now.issues.len, (try f.call(.@"Git.Issues", {})).issues.len);
}

test "a change of an issue is written the same: its title, description, labels, milestone, parent and blockers" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const f = try Fake.create();
    defer f.destroy();
    try bothWithIssues(s, f, repo);
    const ids = @import("fake_git/issues.zig").example_ids;
    const real_next = milestoneNamed(try s.call(.@"Git.Issues", repo, {}), "1.0");
    const fake_next = milestoneNamed(try f.call(.@"Git.Issues", {}), "1.0");
    const changes = [_]t.IssueChange{
        .{ .title = "Every issue is a row" },
        .{ .description = .{ .text = "Rows.\n\nNested.", .edits = 0 } },
        .{ .labels = .{ .add = &.{"design"}, .remove = &.{"bug"} } },
        .{ .milestone = .{} },
        .{ .parent = .{ .id = ids[3] } },
        .{ .blockedBy = .{ .add = &.{ids[4]}, .remove = &.{ids[2]} } },
    };
    for (changes) |each| {
        try s.call(.@"Git.EditIssue", repo, .{ .issue = ids[1], .change = each });
        try f.call(.@"Git.EditIssue", .{ .issue = ids[1], .change = each });
    }
    // A milestone again, by its id on each side.
    try s.call(.@"Git.EditIssue", repo, .{ .issue = ids[3], .change = .{ .milestone = .{ .id = real_next } } });
    try f.call(.@"Git.EditIssue", .{ .issue = ids[3], .change = .{ .milestone = .{ .id = fake_next } } });
    const real = try s.call(.@"Git.Issues", repo, {});
    try expectSameIssues(real, try f.call(.@"Git.Issues", {}));
    for (real.issues) |issue| if (std.mem.eql(u8, issue.id, ids[1])) {
        try std.testing.expectEqualStrings("Every issue is a row", issue.title);
        try std.testing.expectEqualStrings(ids[3], issue.parent.?);
        try std.testing.expectEqual(1, issue.blockedBy.len);
    };
    // What the library refuses is refused on both sides alike: an issue that blocks itself.
    const loop: t.IssueEdit = .{ .issue = ids[1], .change = .{ .blockedBy = .{ .add = &.{ids[1]} } } };
    _ = try s.expectFailure(.@"Git.EditIssue", repo, loop);
    try f.fails(.@"Git.EditIssue", loop);
    // The description was edited once: one that expects none fails as `Issue.Changed` on both
    // sides, and both count the edit.
    for (real.issues) |issue| if (std.mem.eql(u8, issue.id, ids[1])) try expectEqual(1, issue.descriptionEdits);
    const stale: t.IssueEdit = .{ .issue = ids[1], .change = .{ .description = .{ .text = "Mine.", .edits = 0 } } };
    _ = try s.expectError(.@"Git.EditIssue", .@"Issue.Changed", repo, stale);
    try f.failsWith(.@"Git.EditIssue", .@"Issue.Changed", stale);
    try expectSameIssues(try s.call(.@"Git.Issues", repo, {}), try f.call(.@"Git.Issues", {}));
}

test "a comment, a close and a reopen are written the same, and a close of a parent with an open sub-issue fails" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const f = try Fake.create();
    defer f.destroy();
    try bothWithIssues(s, f, repo);
    const ids = @import("fake_git/issues.zig").example_ids;
    const changes = [_]t.IssueChange{ .{ .comment = "Seen.\n\nTwice." }, .{ .state = .closed } };
    for (changes) |each| {
        try s.call(.@"Git.EditIssue", repo, .{ .issue = ids[3], .change = each });
        try f.call(.@"Git.EditIssue", .{ .issue = ids[3], .change = each });
    }
    inline for (.{ try s.call(.@"Git.Issues", repo, {}), try f.call(.@"Git.Issues", {}) }) |read| {
        const issue = for (read.issues) |each| {
            if (std.mem.eql(u8, each.id, ids[3])) break each;
        } else return error.TestExpectedIssue;
        try expectEqual(.closed, issue.state);
        try expectEqual(null, issue.workflow);
        // The close is no comment.
        try expectEqual(1, issue.comments.len);
        try std.testing.expectEqualStrings("Seen.\n\nTwice.", issue.comments[0].text);
        try std.testing.expectEqualStrings("Ada Lovelace", issue.comments[0].author.name);
    }
    try s.call(.@"Git.EditIssue", repo, .{ .issue = ids[3], .change = .{ .state = .open } });
    try f.call(.@"Git.EditIssue", .{ .issue = ids[3], .change = .{ .state = .open } });
    try expectSameStates(try s.call(.@"Git.Issues", repo, {}), try f.call(.@"Git.Issues", {}));
    // The list's issue has its open sub-issue: neither closes it.
    const close: t.IssueEdit = .{ .issue = ids[0], .change = .{ .state = .closed } };
    try std.testing.expectEqualStrings(
        "the issue has open sub-issues; close them first",
        try s.expectFailure(.@"Git.EditIssue", repo, close),
    );
    try f.fails(.@"Git.EditIssue", close);
}

test "the workflow states are written, their issues moved and an edit refused the same" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const f = try Fake.create();
    defer f.destroy();
    try bothWithIssues(s, f, repo);
    const edit: t.WorkflowStatesEdit = .{
        .states = &.{ "todo", "ready", "doing", "review" },
        .renames = &.{ .{ .from = "in-progress", .to = "doing" }, .{ .from = "backlog", .to = "todo" } },
    };
    // The example's git config names the states, which overrides the file.
    const overridden = .@"Issue.WorkflowStatesOverridden";
    _ = try s.expectError(.@"Git.EditWorkflowStates", overridden, repo, edit);
    try f.failsWith(.@"Git.EditWorkflowStates", overridden, edit);
    _ = try s.git("work", &.{ "config", "--unset", "issue.workflowStates" });
    var sim = try @import("fake_git/issues.zig").open(f.arena(), f.repo.git.issues.?);
    try sim.configUnsetValue("issue.workflowStates", "backlog,ready,in-progress");
    try sim.commit();
    try expectSameIssues(try s.call(.@"Git.Issues", repo, {}), try f.call(.@"Git.Issues", {}));

    try s.call(.@"Git.EditWorkflowStates", repo, edit);
    try f.call(.@"Git.EditWorkflowStates", edit);
    try expectSameIssues(try s.call(.@"Git.Issues", repo, {}), try f.call(.@"Git.Issues", {}));
    // The file is one git doesn't track on both.
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        try expectEqual(1, st.changes.len);
        try std.testing.expectEqualStrings(".gitissuez", st.changes[0].path);
        try expectEqual(.untracked, st.changes[0].kind);
    }
    const repeated: t.WorkflowStatesEdit = .{ .states = &.{ "todo", "todo" } };
    _ = try s.expectError(.@"Git.EditWorkflowStates", .@"Issue.WorkflowStateRepeated", repo, repeated);
    try f.failsWith(.@"Git.EditWorkflowStates", .@"Issue.WorkflowStateRepeated", repeated);
}

/// Each issue of `real` and `faked` is in the same state, in the same order.
fn expectSameStates(real: t.Issues, faked: t.Issues) !void {
    try expectEqual(real.issues.len, faked.issues.len);
    for (real.issues, faked.issues) |x, y| {
        try std.testing.expectEqualStrings(x.id, y.id);
        try expectEqual(x.state, y.state);
    }
}

fn expectEqualDeepLabels(x: []const u32, y: []const u32) !void {
    try std.testing.expectEqualSlices(u32, x, y);
    try std.testing.expectEqualSlices(u32, &.{ 1, 2 }, x);
}

fn expectSameStrings(x: []const []const u8, y: []const []const u8) !void {
    try expectEqual(x.len, y.len);
    for (x, y) |a, b| try std.testing.expectEqualStrings(a, b);
}

fn milestoneName(read: t.Issues, id: []const u8) []const u8 {
    for (read.milestones) |m| if (std.mem.eql(u8, m.id, id)) return m.name;
    return "(not there)";
}

/// `real` and `faked` are the same, but for the ids of their milestones, which git-native-issuez
/// draws at random: a milestone is named by its name.
fn expectSameIssues(real: t.Issues, faked: t.Issues) !void {
    const strings = struct {
        fn expect(x: []const []const u8, y: []const []const u8) !void {
            try expectEqual(x.len, y.len);
            for (x, y) |a, b| try std.testing.expectEqualStrings(a, b);
        }
        fn milestone(of: t.Issues, id: ?[]const u8) ?[]const u8 {
            const named = id orelse return null;
            for (of.milestones) |m| if (std.mem.eql(u8, m.id, named)) return m.name;
            return "(not there)";
        }
    };
    try strings.expect(real.labels, faked.labels);
    try strings.expect(real.workflowStates, faked.workflowStates);
    try expectEqual(real.configuredStates, faked.configuredStates);
    try expectEqual(real.workflowSource, faked.workflowSource);
    try expectEqual(real.notPushed, faked.notPushed);
    try expectEqual(real.unmerged, faked.unmerged);
    try expectEqual(real.milestones.len, faked.milestones.len);
    for (real.milestones, faked.milestones) |x, y| {
        try std.testing.expectEqualStrings(x.name, y.name);
        try expectEqual(.{ x.status, x.done, x.total }, .{ y.status, y.done, y.total });
    }
    try expectEqual(real.issues.len, faked.issues.len);
    for (real.issues, faked.issues) |x, y| {
        try std.testing.expectEqualDeep(
            .{ x.id, x.shortId, x.title, x.state, x.labels, x.parent, x.blockedBy, x.workflow, x.description },
            .{ y.id, y.shortId, y.title, y.state, y.labels, y.parent, y.blockedBy, y.workflow, y.description },
        );
        try std.testing.expectEqualDeep(x.author, y.author);
        try std.testing.expectEqualDeep(x.comments, y.comments);
        try std.testing.expectEqualDeep(strings.milestone(real, x.milestone), strings.milestone(faked, y.milestone));
    }
}

test "a rebase, a reorder and a squash refuse a change of a tracked file, and nothing changes" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    _ = try s.git("work", &.{ "branch", "topic", "HEAD~1" });
    try s.write("work/a.txt", "a, changed\n");
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    try f.commit("Add c", &.{.{ .path = "c.txt", .kind = .new }});
    try f.call(.@"Git.Branch", .{ .name = "topic" });
    try f.change(&.{.{ .path = "a.txt", .kind = .modified }});

    const real_head = try revParse(s, "HEAD");
    _ = try s.expectFailure(.@"Git.Rebase", repo, .{ .branch = "topic" });
    try f.fails(.@"Git.Rebase", .{ .branch = "topic" });
    const real_shas: []const []const u8 = &.{try revParse(s, "HEAD~1")};
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = real_shas });
    try f.fails(.@"Git.Reorder", .{ .shas = &.{f.head(1)} });
    _ = try s.expectFailure(.@"Git.Squash", repo, .{
        .shas = real_shas,
        .onto = try revParse(s, "HEAD~2"),
        .summary = "Squashed",
        .description = "",
    });
    try f.fails(.@"Git.Squash", .{
        .shas = &.{f.head(1)},
        .onto = f.head(2),
        .summary = "Squashed",
        .description = "",
    });

    try std.testing.expectEqualStrings(real_head, try revParse(s, "HEAD"));
    try std.testing.expectEqualStrings("Add c", (try f.status()).commits[0].summary);
    for ([_]t.Status{ try s.status(repo), try f.status() }) |after| {
        try expectEqual(null, after.operation);
        try expectChanges(&.{.{ .path = "a.txt", .kind = .modified }}, after.changes);
    }
}

test "a merge is listed as one, a reorder or a squash that writes it again fails, and one after it doesn't" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "side" });
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    _ = try s.git("work", &.{ "merge", "--quiet", "--no-ff", "-m", "Merge side", "side" });
    try s.commitFile("work", "d.txt", "d\n", "Add d");
    try s.commitFile("work", "e.txt", "e\n", "Add e");
    const real = [_][]const u8{ try revParse(s, "HEAD"), try revParse(s, "HEAD~1"), try revParse(s, "HEAD~2") };
    const real_c = try revParse(s, "HEAD~2^1");

    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.world.makeBranch(f.repo, "side");
    try f.call(.@"Git.Switch", .{ .branch = "side" });
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    try f.call(.@"Git.Switch", .{ .branch = "main" });
    try f.commit("Add c", &.{.{ .path = "c.txt", .kind = .new }});
    try f.call(.@"Git.Merge", .{ .branch = "side", .strategy = .merge });
    try f.commit("Add d", &.{.{ .path = "d.txt", .kind = .new }});
    try f.commit("Add e", &.{.{ .path = "e.txt", .kind = .new }});
    const faked = [_][]const u8{ f.head(0), f.head(1), f.head(2) };
    const fake_c = f.head(3);

    for ([_]t.Status{ try s.status(repo), try f.status() }) |listed| {
        for (listed.commits, 0..) |commit, i| try expectEqual(i == 2, commit.merge);
    }

    // Moved right before the merge or a commit before it, or squashed into the merge, it is
    // written again.
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = real[0..1], .before = real[2] });
    try f.fails(.@"Git.Reorder", .{ .shas = faked[0..1], .before = faked[2] });
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = real[0..1], .before = real_c });
    try f.fails(.@"Git.Reorder", .{ .shas = faked[0..1], .before = fake_c });
    _ = try s.expectFailure(.@"Git.Squash", repo, .{
        .shas = real[1..2],
        .onto = real[2],
        .summary = "Squashed",
        .description = "",
    });
    try f.fails(.@"Git.Squash", .{ .shas = faked[1..2], .onto = faked[2], .summary = "Squashed", .description = "" });

    // Moved right before the commit after the merge, only the commits after it are written again.
    try s.call(.@"Git.Reorder", repo, .{ .shas = real[0..1], .before = real[1] });
    try f.call(.@"Git.Reorder", .{ .shas = faked[0..1], .before = faked[1] });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |after| {
        try std.testing.expectEqualStrings("Add d", after.commits[0].summary);
        try std.testing.expectEqualStrings("Add e", after.commits[1].summary);
        try expect(after.commits[2].merge);
    }
}

test "a history with merges lists its commits by topology as git does, each with its parents" {
    // main: a, c, merge of side (b1, b2), d, merge of other (o); side and other branch off a and c.
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "side" });
    try s.commitFile("work", "b.txt", "b\n", "Add b1");
    try s.commitFile("work", "b.txt", "bb\n", "Add b2");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "other" });
    try s.commitFile("work", "o.txt", "o\n", "Add o");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    _ = try s.git("work", &.{ "merge", "--quiet", "--no-ff", "-m", "Merge side", "side" });
    try s.commitFile("work", "d.txt", "d\n", "Add d");
    _ = try s.git("work", &.{ "merge", "--quiet", "--no-ff", "-m", "Merge other", "other" });

    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.world.makeBranch(f.repo, "side");
    try f.call(.@"Git.Switch", .{ .branch = "side" });
    try f.commit("Add b1", &.{.{ .path = "b.txt", .kind = .new }});
    try f.commit("Add b2", &.{.{ .path = "b.txt", .kind = .modified }});
    try f.call(.@"Git.Switch", .{ .branch = "main" });
    try f.commit("Add c", &.{.{ .path = "c.txt", .kind = .new }});
    try f.world.makeBranch(f.repo, "other");
    try f.call(.@"Git.Switch", .{ .branch = "other" });
    try f.commit("Add o", &.{.{ .path = "o.txt", .kind = .new }});
    try f.call(.@"Git.Switch", .{ .branch = "main" });
    try f.call(.@"Git.Merge", .{ .branch = "side", .strategy = .merge });
    try f.commit("Add d", &.{.{ .path = "d.txt", .kind = .new }});
    try f.call(.@"Git.Merge", .{ .branch = "other", .strategy = .merge });

    // After a merge, the commits it brought, then those of the branch it was made on; a merge's
    // summary is each one's own.
    const order = [_][]const u8{ "", "Add o", "Add d", "", "Add b2", "Add b1", "Add c", "Add a" };
    const real_head = try revParse(s, "HEAD");
    const page: t.HistoryPage = .{ .from = real_head, .offset = 0, .limit = 10, .order = .topology };
    const real = try s.call(.@"Git.Log", repo, page);
    var fake_page = page;
    fake_page.from = f.head(0);
    const faked = try f.call(.@"Git.Log", fake_page);
    for ([_]t.HistoryResult{ real, faked }) |listed| {
        // The commits made here, over what the repository starts with.
        try expect(listed.commits.len >= order.len);
        try expect(listed.commits[0].merge and listed.commits[0].parents.len == 2);
        for (listed.commits[0..order.len], order) |commit, summary| {
            if (summary.len != 0) try std.testing.expectEqualStrings(summary, commit.summary);
        }
        try expect(listed.commits[3].merge);
        // Each commit's first parent is the commit it continues, the first commit has none.
        try std.testing.expectEqualStrings(listed.commits[7].sha, listed.commits[6].parents[0]);
        try expectEqual(0, listed.commits[listed.commits.len - 1].parents.len);
    }
    // A page of it starts where the one before ended, in the same order.
    var second = page;
    second.offset = 2;
    second.limit = 2;
    try std.testing.expectEqualStrings(real.commits[2].sha, (try s.call(.@"Git.Log", repo, second)).commits[0].sha);
    // And the status reads its first page in it.
    var asked: t.StatusRead = .{ .worktree = repo, .repository = repo };
    asked.order = .topology;
    const read = try s.call(.@"Git.Status", null, asked);
    try std.testing.expectEqualStrings("Add o", read.commits[1].summary);
    try expectEqual(.topology, read.order);
}

/// The patch of the first changed line of the diff of `path` in the working tree of `repo`, or of
/// the fake's, to add to the index or to take back out of the working tree, as `action` says.
fn firstLine(
    a: Allocator,
    diff: t.LoadedDiff,
    path: []const u8,
    action: t.PatchAction,
) !t.Patch {
    const all = app_lines.flat(a, diff.hunks);
    const picks = try a.alloc(bool, all.len);
    @memset(picks, false);
    for (all, picks) |line, *pick| if (line.kind != .context) {
        pick.* = true;
        break;
    };
    const hunks = switch (action) {
        .stage => app_lines.stagePatch(a, diff.hunks, picks),
        .discard => app_lines.discardPatch(a, diff.hunks, picks),
    };
    const files = try a.alloc(t.FilePatch, 1);
    files[0] = .{ .path = path, .hunks = hunks };
    return .{ .files = files, .action = action };
}

test "a commit of some lines of a file leaves the others a change, and a new file a modified one" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n", "Add a");
    try s.write("work/a.txt", "1\ntwo\n3\nfour\n");
    try s.write("work/n.txt", "x\ny\n");
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.change(&.{ .{ .path = "a.txt", .kind = .modified }, .{ .path = "n.txt", .kind = .new } });

    for ([_][]const u8{ "a.txt", "n.txt" }) |path| {
        const of: t.DiffRequest = .{ .extent = .{ .plain = .{ .working = .{ .path = path } } } };
        try s.call(.@"Git.ResetIndex", repo, .{});
        try s.call(.@"Git.Apply", repo, try firstLine(s.arena(), try s.call(.@"Git.Diff", repo, of), path, .stage));
        try s.call(.@"Git.Commit", repo, message("Some lines"));
        try f.call(.@"Git.ResetIndex", .{});
        try f.call(.@"Git.Apply", try firstLine(f.arena(), try f.call(.@"Git.Diff", of), path, .stage));
        try f.call(.@"Git.Commit", message("Some lines"));
    }
    for ([_]t.Status{ try s.status(repo), try f.status() }) |after| {
        try expectChanges(&.{
            .{ .path = "a.txt", .kind = .modified },
            .{ .path = "n.txt", .kind = .modified },
        }, after.changes);
        try std.testing.expectEqualStrings("Some lines", after.commits[0].summary);
    }
}

test "a patch of lines the index already holds is refused" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n", "Add a");
    try s.write("work/a.txt", "1\ntwo\n3\n");
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.change(&.{.{ .path = "a.txt", .kind = .modified }});

    const of: t.DiffRequest = .{ .extent = .{ .plain = .{ .working = .{ .path = "a.txt" } } } };
    const real_patch = try firstLine(s.arena(), try s.call(.@"Git.Diff", repo, of), "a.txt", .stage);
    const fake_patch = try firstLine(f.arena(), try f.call(.@"Git.Diff", of), "a.txt", .stage);
    try s.call(.@"Git.Apply", repo, real_patch);
    try f.call(.@"Git.Apply", fake_patch);
    _ = try s.expectFailure(.@"Git.Apply", repo, real_patch);
    try f.fails(.@"Git.Apply", fake_patch);
}

test "a discard of some lines of a file leaves it a change, and of the last one none" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n", "Add a");
    try s.write("work/a.txt", "1\ntwo\n3\n");
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.change(&.{.{ .path = "a.txt", .kind = .modified }});

    const of: t.DiffRequest = .{ .extent = .{ .plain = .{ .working = .{ .path = "a.txt" } } } };
    try s.call(.@"Git.Apply", repo, try firstLine(s.arena(), try s.call(.@"Git.Diff", repo, of), "a.txt", .discard));
    try f.call(.@"Git.Apply", try firstLine(f.arena(), try f.call(.@"Git.Diff", of), "a.txt", .discard));
    for ([_]t.Status{ try s.status(repo), try f.status() }) |after| {
        try expectChanges(&.{.{ .path = "a.txt", .kind = .modified }}, after.changes);
    }
    // One line at a time, until none is left: the file is no change any more.
    while ((try s.status(repo)).changes.len != 0) {
        const diff = try s.call(.@"Git.Diff", repo, of);
        try s.call(.@"Git.Apply", repo, try firstLine(s.arena(), diff, "a.txt", .discard));
    }
    while ((try f.status()).changes.len != 0) {
        try f.call(.@"Git.Apply", try firstLine(f.arena(), try f.call(.@"Git.Diff", of), "a.txt", .discard));
    }
    // A patch of a file that is no change applies in neither.
    const none = try firstLine(s.arena(), .{ .hunks = &.{.{
        .header = "",
        .oldStart = 1,
        .oldLines = 1,
        .newStart = 1,
        .newLines = 1,
        .lines = &.{
            .{ .kind = .removed, .oldLine = 1, .text = "1" },
            .{ .kind = .added, .newLine = 1, .text = "one" },
        },
    }} }, "a.txt", .discard);
    _ = try s.expectFailure(.@"Git.Apply", repo, none);
    try f.fails(.@"Git.Apply", none);
}

test "a diff has git's lines, of a change, of a commit and of the stash, expanded, whole and hiding white space" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    const f = try Fake.create();
    defer f.destroy();
    var base: std.ArrayList(u8) = .empty;
    for (1..31) |n| {
        if (n % 7 == 1) {
            try base.print(f.arena(), "section {d}\n", .{n});
        } else try base.print(f.arena(), "    line {d}\n", .{n});
    }
    const at = struct {
        fn at(text: []const u8, line: []const u8) usize {
            return std.mem.find(u8, text, line).?;
        }
    }.at;
    const b = base.items;
    // The third line and the twentieth changed, and a last line without a line end added.
    const changed = try std.mem.concat(f.arena(), u8, &.{
        b[0..at(b, "    line 3\n")],                      "    line three\n",
        b[at(b, "    line 4\n")..at(b, "    line 20\n")], "    line twenty\n",
        b[at(b, "    line 21\n")..],                      "the end",
    });
    const spaced = "a  b\nc\n";
    const files = [_]struct { []const u8, []const u8, []const u8 }{
        .{ "a.txt", base.items, changed },
        .{ "b.txt", "a b\nc\n", spaced },
    };
    for (files) |file| {
        const path, const before, const after = file;
        try s.commitFile("work", path, before, "Add it");
        try f.call(.@"File.Write", .{ .path = path, .text = before });
        try f.call(.@"Git.Add", .{ .paths = &.{path} });
        try f.call(.@"Git.Commit", message("Add it"));
        try s.write(try std.fs.path.join(s.arena(), &.{ "work", path }), after);
        try f.call(.@"File.Write", .{ .path = path, .text = after });
    }
    try s.write("work/n.txt", "new\nfile\n");
    try f.call(.@"File.Write", .{ .path = "n.txt", .text = "new\nfile\n" });

    const Of = struct {
        fn working(path: []const u8, extent: enum { plain, whole, expanded }, hide: bool) t.DiffRequest {
            const of: t.DiffOf = .{ .working = .{ .path = path } };
            return .{ .hideWhitespace = hide, .extent = switch (extent) {
                .plain => .{ .plain = of },
                .whole => .{ .wholeFile = of },
                .expanded => .{ .expanded = .{ .of = of, .shown = &.{.{ .from = 10, .to = 12 }} } },
            } };
        }
    };
    const requests = [_]t.DiffRequest{
        Of.working("a.txt", .plain, false),
        Of.working("a.txt", .whole, false),
        Of.working("a.txt", .expanded, false),
        Of.working("b.txt", .plain, false),
        Of.working("b.txt", .plain, true),
        Of.working("n.txt", .plain, false),
    };
    for (requests) |request| {
        try expectSameDiff(try s.call(.@"Git.Diff", repo, request), try f.call(.@"Git.Diff", request));
    }
    // The commit's, and the stash's once the changes are put away.
    const heads = [_][]const u8{ try revParse(s, "HEAD"), f.head(0) };
    var commit_diffs: [2]t.LoadedDiff = undefined;
    for (heads, &commit_diffs, 0..) |head, *read, side| {
        const of: t.DiffRequest = .{ .extent = .{ .plain = .{ .commit = .{ .shas = &.{head}, .path = "b.txt" } } } };
        read.* = try if (side == 0) s.call(.@"Git.Diff", repo, of) else f.call(.@"Git.Diff", of);
    }
    try expectSameDiff(commit_diffs[0], commit_diffs[1]);
    _ = try s.call(.@"Git.StashPush", repo, {});
    _ = try f.call(.@"Git.StashPush", {});
    for ([_][]const u8{ "a.txt", "n.txt" }) |path| {
        const of_stash: t.DiffRequest = .{ .extent = .{ .plain = .{ .stash = .{ .path = path } } } };
        try expectSameDiff(try s.call(.@"Git.Diff", repo, of_stash), try f.call(.@"Git.Diff", of_stash));
    }
}

/// Expects the diffs git and the fake read to be the same, line by line.
fn expectSameDiff(real: t.LoadedDiff, faked: t.LoadedDiff) !void {
    try std.testing.expectEqualDeep(real, faked);
}

test "a diff too long to read has no lines, and one not in UTF-8 says so, of the working tree and of a commit" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    const long = repo_file.too_long_file;
    const latin = repo_file.not_utf8_file;
    // Longer than the executors read, as their test of it writes one.
    const line = "a line of a file that grows far beyond what a diff view shows\n";
    const text = try s.arena().alloc(u8, sandbox.exec.changes.diff_cap + 64 * line.len);
    for (0..text.len / line.len) |i| @memcpy(text[i * line.len ..][0..line.len], line);
    @memset(text[text.len / line.len * line.len ..], '\n');
    try s.write("work/" ++ long, text);
    try s.write("work/" ++ latin, "caf\xe9\nna\xefve\n");
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.change(&.{ .{ .path = long, .kind = .new }, .{ .path = latin, .kind = .new } });

    const paths = [_][]const u8{ long, latin };
    const contents = [_]t.DiffContent{ .tooLong, .text };
    for (paths, contents) |path, content| {
        const of: t.DiffRequest = .{ .extent = .{ .plain = .{ .working = .{ .path = path } } } };
        for ([_]t.LoadedDiff{ try s.call(.@"Git.Diff", repo, of), try f.call(.@"Git.Diff", of) }) |diff| {
            try expectEqual(content, diff.content);
            try expectEqual(content == .text, diff.notUtf8);
            try expectEqual(content == .text, diff.hunks.len != 0);
        }
    }
    // The diff of each in the commit that adds them, which the fake holds without its lines.
    _ = try s.commit(repo, message("Add them"), &paths);
    try f.call(.@"Git.Add", .{ .paths = &paths });
    try f.call(.@"Git.Commit", message("Add them"));
    const heads = [_][]const u8{ try revParse(s, "HEAD"), f.head(0) };
    for (paths, contents) |path, content| {
        for (heads, 0..) |head, side| {
            const of: t.DiffRequest = .{ .extent = .{ .plain = .{ .commit = .{ .shas = &.{head}, .path = path } } } };
            const diff = try if (side == 0) s.call(.@"Git.Diff", repo, of) else f.call(.@"Git.Diff", of);
            try expectEqual(content, diff.content);
            try expectEqual(content == .text, diff.notUtf8);
        }
    }
}

test "an add of no path adds every change, a new file and the rest of one partly added, and no ignored file" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n", "Add a");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    try s.write("work/a.txt", "1\ntwo\n3\nfour\n");
    try s.remove("work/b.txt");
    try s.write("work/n.txt", "n\n");
    try s.call(.@"File.Write", repo, .{ .path = ".gitignore", .text = "*.log\n" });
    try s.call(.@"File.Write", repo, .{ .path = "x.log", .text = "x\n" });
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    try f.change(&.{
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "b.txt", .kind = .deleted },
        .{ .path = "n.txt", .kind = .new },
    });
    try f.call(.@"File.Write", .{ .path = ".gitignore", .text = "*.log\n" });
    try f.call(.@"File.Write", .{ .path = "x.log", .text = "x\n" });

    const of: t.DiffRequest = .{ .extent = .{ .plain = .{ .working = .{ .path = "a.txt" } } } };
    try s.call(.@"Git.Apply", repo, try firstLine(s.arena(), try s.call(.@"Git.Diff", repo, of), "a.txt", .stage));
    try f.call(.@"Git.Apply", try firstLine(f.arena(), try f.call(.@"Git.Diff", of), "a.txt", .stage));
    try s.call(.@"Git.Add", repo, .{ .paths = &.{} });
    try f.call(.@"Git.Add", .{ .paths = &.{} });
    try s.call(.@"Git.Commit", repo, message("All"));
    try f.call(.@"Git.Commit", message("All"));

    const real = try s.call(.@"Git.Diff", repo, .{ .extent = .{ .plain = .{
        .commits = .{ .shas = &.{try revParse(s, "HEAD")} },
    } } });
    const faked = try f.call(.@"Git.Diff", .{ .extent = .{ .plain = .{ .commits = .{ .shas = &.{f.head(0)} } } } });
    for ([_][]const t.ChangedFile{ real.files, faked.files }) |files| try expectFiles(&.{
        .{ .path = ".gitignore", .kind = .new },
        .{ .path = "a.txt", .kind = .modified },
        .{ .path = "b.txt", .kind = .deleted },
        .{ .path = "n.txt", .kind = .new },
    }, files);
    for ([_]t.Status{ try s.status(repo), try f.status() }) |after| try expectChanges(&.{}, after.changes);
}

test "another git's lock of the index fails what writes it, and a folder that is no repository fails all" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("work/a.txt", "a, changed\n");
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.change(&.{.{ .path = "a.txt", .kind = .modified }});

    try s.write("work/.git/index.lock", "");
    f.repo.locked = true;
    const locked: M.Error = .@"Repository.Locked";
    _ = try s.expectError(.@"Git.Add", locked, repo, .{ .paths = &.{"a.txt"} });
    try f.failsWith(.@"Git.Add", locked, .{ .paths = &.{"a.txt"} });
    _ = try s.expectError(.@"Git.StashPush", locked, repo, {});
    try f.failsWith(.@"Git.StashPush", locked, {});
    // A status reads on beside the lock, and finds the change where it was.
    for ([_]t.Status{ try s.status(repo), try f.call(.@"Git.Status", sandbox.readIn(f.path)) }) |read| {
        try expectChanges(&.{.{ .path = "a.txt", .kind = .modified }}, read.changes);
        try expect(!read.stash);
    }

    try s.remove("work/.git");
    f.repo.away = .not_repository;
    const missing: M.Error = .@"Repository.Missing";
    _ = try s.expectError(.@"Git.Status", missing, null, .{ .worktree = repo, .repository = repo });
    try f.failsWith(.@"Git.Status", missing, .{ .worktree = f.path, .repository = f.path });
    _ = try s.expectError(.@"Git.Log", missing, repo, .{ .from = "HEAD", .offset = 0, .limit = 1 });
    try f.failsWith(.@"Git.Log", missing, .{ .from = f.head(0), .offset = 0, .limit = 1 });
}

test "an abort of a `git am` fails beside another git's lock of the index, but where HEAD moved since it stopped" {
    // Surprising: `git am --abort` sets the index back only where HEAD is where the am stopped
    // (`safe_to_abort` of git's builtin/am.c); where a commit moved it since, git forgets the am
    // and leaves the index, so the lock is in its way no more. The fake keeps the HEAD an am last
    // stopped at too.
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    try s.write("mail.mbox",
        \\From 0000000000000000000000000000000000000000 Mon Sep 17 00:00:00 2001
        \\From: Grace Hopper <grace@example.com>
        \\Date: Mon, 1 Jan 2024 00:00:00 +0000
        \\Subject: [PATCH] Change absent.txt
        \\
        \\---
        \\
        \\diff --git a/absent.txt b/absent.txt
        \\index 1111111..2222222 100644
        \\--- a/absent.txt
        \\+++ b/absent.txt
        \\@@ -1 +1 @@
        \\-old
        \\+new
        \\--
        \\2.54.0
        \\
        \\
    );
    // The patch doesn't apply, and the am waits.
    try s.gitFails("work", &.{ "am", "--quiet", try s.path("mail.mbox") });
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.world.stopNotApplied(f.repo, .am, "Change absent.txt", &.{});
    const locked: M.Error = .@"Repository.Locked";

    // Where HEAD is where the am stopped, both refuse the abort.
    try s.write("work/.git/index.lock", "");
    f.repo.locked = true;
    _ = try s.expectError(.@"Git.Abort", locked, repo, {});
    try f.failsWith(.@"Git.Abort", locked, {});
    try expectEqual(.am, (try s.status(repo)).operation.?);
    try expectEqual(.am, (try f.status()).operation.?);

    // A commit while the am waits moves HEAD: both abort beside the lock.
    try s.remove("work/.git/index.lock");
    f.repo.locked = false;
    try s.write("work/b.txt", "b\n");
    try expectEqual(.am, (try s.commit(repo, message("Add b"), &.{"b.txt"})).operation.?);
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    try expectEqual(.am, (try f.status()).operation.?);
    try s.write("work/.git/index.lock", "");
    f.repo.locked = true;
    try s.call(.@"Git.Abort", repo, {});
    try expectEqual(null, (try s.status(repo)).operation);
    try f.call(.@"Git.Abort", {});
    try expectEqual(null, (try f.status()).operation);
    try expectEqual(2 + 1, (try f.status()).totalCommits);
}

test "a repository's folder in the trash is gone, and its linked worktrees hold no repository" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    const tree = try s.path("trees/topic");
    try s.call(.@"Git.WorktreeAdd", repo, .{ .path = tree, .branch = "topic" });
    const f = try Fake.create();
    defer f.destroy();
    try f.world.makeBranch(f.repo, "topic");
    const fake_tree = "/fake/trees/topic";
    try f.call(.@"Git.WorktreeAdd", .{ .path = fake_tree, .branch = "topic" });

    // The platform moves the folder to the trash: for git it is gone, as one deleted.
    try s.remove("work");
    try f.call(.@"Folder.Trash", .{ .path = f.path });
    const missing: M.Error = .@"Repository.Missing";
    _ = try s.expectError(.@"Git.Status", missing, null, .{ .worktree = repo, .repository = repo });
    try f.failsWith(.@"Git.Status", missing, .{ .worktree = f.path, .repository = f.path });
    // The linked worktree's folder is there, and its git folder went with the repository.
    _ = try s.expectError(.@"Git.Status", missing, null, .{ .worktree = tree, .repository = tree });
    try std.testing.expectError(
        error.Failed,
        f.world.perform(f.arena(), .@"Git.Status", fake_tree, sandbox.readIn(fake_tree)),
    );
    try expectEqual(missing, f.world.failed_with);
}

test "a new repository and a clone are made in the folder of a repository in the trash, not added from it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "remote.git" });
    const url = try s.path("remote.git");
    const cloned = try s.init("cloned");
    const f = try Fake.create();
    defer f.destroy();
    _ = try f.world.makeRemote("/fake/remote.git");
    const fake_cloned = (try f.world.addRepository("/fake/cloned")).path;

    try s.remove("work");
    try f.call(.@"Folder.Trash", .{ .path = f.path });
    try s.remove("cloned");
    try f.call(.@"Folder.Trash", .{ .path = fake_cloned });
    // A folder that is gone is none git finds the top of.
    _ = try s.expectFailure(.@"Git.TopLevel", repo, .{ .path = repo });
    try std.testing.expectError(
        error.Failed,
        f.world.performFor(f.arena(), .@"Git.TopLevel", .{ .repository = f.path }, .{ .path = f.path }),
    );
    try expectEqual(.@"Git.Failed", f.world.failed_with);
    // A new repository is made there, on a branch without a commit, and a clone of an empty remote.
    for ([_][2][]const u8{ .{ repo, f.path }, .{ cloned, fake_cloned } }, 0..) |paths, i| {
        const real, const faked = paths;
        const subject: t.Subject = .{ .repository = faked };
        if (i == 0) {
            _ = try s.call(.@"Git.Init", real, .{ .path = real });
            _ = try f.world.performFor(f.arena(), .@"Git.Init", subject, .{ .path = faked });
        } else {
            try s.call(.@"Git.Clone", real, .{ .source = url, .path = real });
            const fake_clone: t.CloneRequest = .{ .source = "/fake/remote.git", .path = faked };
            _ = try f.world.performFor(f.arena(), .@"Git.Clone", subject, fake_clone);
        }
        const read = try s.status(real);
        const fake_read = try f.world.performFor(f.arena(), .@"Git.Status", subject, sandbox.readIn(faked));
        for ([_]t.Status{ read, fake_read }) |made| {
            try std.testing.expectEqualStrings("main", made.branch);
            try expectEqual(0, made.totalCommits);
            try expectEqual(i == 1, made.remote);
            // The clone's branch without a commit tracks the remote's of its name, as git's config
            // says of any clone.
            if (i == 1) try std.testing.expectEqualStrings("main", made.remotes[0].trackedBy[0]);
        }
    }
}

test "a linked worktree's folder in the trash is gone, and the main one lists it still" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    const tree = try s.path("trees/topic");
    try s.call(.@"Git.WorktreeAdd", repo, .{ .path = tree, .branch = "topic" });
    const f = try Fake.create();
    defer f.destroy();
    try f.world.makeBranch(f.repo, "topic");
    const fake_tree = "/fake/trees/topic";
    try f.call(.@"Git.WorktreeAdd", .{ .path = fake_tree, .branch = "topic" });

    try s.remove("trees/topic");
    try f.call(.@"Folder.Trash", .{ .path = fake_tree });
    const missing: M.Error = .@"Repository.Missing";
    _ = try s.expectError(.@"Git.Status", missing, null, .{ .worktree = tree, .repository = tree });
    try std.testing.expectError(
        error.Failed,
        f.world.perform(f.arena(), .@"Git.Status", fake_tree, sandbox.readIn(fake_tree)),
    );
    try expectEqual(missing, f.world.failed_with);
    // git lists it, as one to prune, until `git worktree prune`.
    try expectEqual(2, (try s.status(repo)).worktrees.len);
    try expectEqual(2, (try f.status()).worktrees.len);
}

test "the worktree that is open is not removed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    const f = try Fake.create();
    defer f.destroy();
    _ = try s.expectFailure(.@"Git.WorktreeRemove", repo, .{ .worktree = repo });
    try f.fails(.@"Git.WorktreeRemove", .{ .worktree = f.path });
}

test "a worktree takes a branch no worktree has checked out, the status lists it, and only a linked one is removed" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    const tree = try s.path("trees/topic");
    const f = try Fake.create();
    defer f.destroy();
    try f.world.makeBranch(f.repo, "topic");
    const fake_tree = "/fake/trees/topic";

    try s.call(.@"Git.WorktreeAdd", repo, .{ .path = tree, .branch = "topic" });
    try f.call(.@"Git.WorktreeAdd", .{ .path = fake_tree, .branch = "topic" });
    // Read in the linked worktree, the status lists both, the main one first, with their branches.
    const real = try s.status(tree);
    const faked = try f.world.perform(f.arena(), .@"Git.Status", fake_tree, sandbox.readIn(fake_tree));
    for ([_]t.Status{ real, faked }) |listed| {
        try expectEqual(2, listed.worktrees.len);
        try expect(listed.worktrees[0].main and !listed.worktrees[1].main);
        try std.testing.expectEqualStrings("main", listed.worktrees[0].branch.?);
        try std.testing.expectEqualStrings("topic", listed.worktrees[1].branch.?);
        try std.testing.expectEqualStrings("topic", listed.branch);
        try std.testing.expectEqualStrings(listed.repository.?, listed.worktrees[1].path);
    }
    // A branch another worktree has checked out is refused, and so is a folder that holds one.
    _ = try s.expectFailure(.@"Git.WorktreeAdd", repo, .{ .path = try s.path("trees/x"), .branch = "topic" });
    try f.fails(.@"Git.WorktreeAdd", .{ .path = "/fake/trees/x", .branch = "topic" });
    _ = try s.expectFailure(.@"Git.WorktreeAdd", repo, .{ .path = try s.path("trees/y"), .branch = "main" });
    try f.fails(.@"Git.WorktreeAdd", .{ .path = "/fake/trees/y", .branch = "main" });
    // The main one is not removed from a linked one; a linked one is from the main one.
    _ = try s.expectFailure(.@"Git.WorktreeRemove", tree, .{ .worktree = repo });
    try std.testing.expectError(
        error.Failed,
        f.world.perform(f.arena(), .@"Git.WorktreeRemove", fake_tree, .{ .worktree = f.path }),
    );
    try s.call(.@"Git.WorktreeRemove", repo, .{ .worktree = tree });
    try f.call(.@"Git.WorktreeRemove", .{ .worktree = fake_tree });
    try expectEqual(1, (try s.status(repo)).worktrees.len);
    try expectEqual(1, (try f.status()).worktrees.len);
}

test "worktrees share commits, branches and the stash, and a branch another has checked out stays" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "branch", "topic" });
    const tree = try s.path("trees/topic");
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.world.makeBranch(f.repo, "topic");
    const fake_tree = "/fake/trees/topic";
    try s.call(.@"Git.WorktreeAdd", repo, .{ .path = tree, .branch = "topic" });
    try f.call(.@"Git.WorktreeAdd", .{ .path = fake_tree, .branch = "topic" });
    const inTree = struct {
        fn call(fk: *Fake, comptime effect: M.Effect, request: M.RequestOf(effect)) !M.ResultOf(effect) {
            return fk.world.perform(fk.arena(), effect, "/fake/trees/topic", request);
        }
    }.call;

    // A commit and a stash made in the linked worktree are seen in the main one, the stash as
    // topic's, which main has not (ADR 0247).
    try s.write("trees/topic/b.txt", "b\n");
    _ = try s.commit(tree, message("Add b"), &.{"b.txt"});
    try inTree(f, .@"File.Write", .{ .path = "b.txt", .text = "b\n" });
    try inTree(f, .@"Git.Add", .{ .paths = &.{"b.txt"} });
    try inTree(f, .@"Git.Commit", message("Add b"));
    try s.write("trees/topic/a.txt", "a, changed\n");
    try expect((try s.call(.@"Git.StashPush", tree, {})).stashed);
    try inTree(f, .@"File.Write", .{ .path = "a.txt", .text = "a, changed\n" });
    try expect((try inTree(f, .@"Git.StashPush", {})).stashed);
    for ([_]t.Status{ try s.status(repo), try f.status() }) |main| {
        try expect(!main.stash);
        try std.testing.expectEqualStrings("main", main.branch);
        try std.testing.expectEqualStrings("Add a", main.commits[0].summary);
    }
    const topics = [_]t.Status{
        try s.call(.@"Git.Status", tree, sandbox.readIn(tree)),
        try inTree(f, .@"Git.Status", sandbox.readIn(fake_tree)),
    };
    for (topics) |topic| try expect(topic.stash);
    try expectEqual(1, std.mem.count(u8, try s.git("work", &.{ "stash", "list" }), "\n"));
    const real_topic = try revParse(s, "topic");
    const fake_topic = (try inTree(f, .@"Git.Status", sandbox.readIn(fake_tree))).commits[0].sha;
    const real_log = try s.call(.@"Git.Log", repo, .{ .from = real_topic, .offset = 0, .limit = 1 });
    const fake_log = try f.call(.@"Git.Log", .{ .from = fake_topic, .offset = 0, .limit = 1 });
    for ([_]t.HistoryResult{ real_log, fake_log }) |log| {
        try std.testing.expectEqualStrings("Add b", log.commits[0].summary);
    }

    // The branch the linked worktree has checked out is not deleted, nor checked out here.
    _ = try s.expectFailure(.@"Git.BranchDelete", repo, .{ .branch = "topic", .deleteRemote = false });
    try f.fails(.@"Git.BranchDelete", .{ .branch = "topic", .deleteRemote = false });
    _ = try s.expectFailure(.@"Git.Switch", repo, .{ .branch = "topic" });
    try f.fails(.@"Git.Switch", .{ .branch = "topic" });
}

test "a branch's upstream names its remote, which fetch and push use, and origin removed leaves the other" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "up.git" });
    _ = try s.git("work", &.{ "remote", "add", "origin", try s.path("origin.git") });
    _ = try s.git("work", &.{ "remote", "add", "upstream", try s.path("up.git") });
    _ = try s.git("work", &.{ "push", "--quiet", "--set-upstream", "upstream", "main" });
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.call(.@"Git.SetRemote", .{ .remote = "origin", .remoteUrl = "/fake/origin.git" });
    try f.world.publishTo(f.repo, "upstream", "/fake/up.git", "main");

    try s.write("work/b.txt", "b\n");
    _ = try s.commit(repo, message("Add b"), &.{"b.txt"});
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        try std.testing.expectEqualStrings("upstream", st.remoteName.?);
        try expectEqual(1, st.ahead);
        try std.testing.expectEqualStrings("main", st.published[0]);
    }
    try s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain });
    try f.call(.@"Git.Push", .{ .branch = "main", .kind = .plain });
    try s.call(.@"Git.Fetch", repo, .{ .branch = "main" });
    try f.call(.@"Git.Fetch", .{ .branch = "main" });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        try expectEqual(0, st.ahead);
        try expect(st.commits[0].pushed);
    }
    // origin has none of it.
    try std.testing.expectEqualStrings("", try s.git("", &.{ "ls-remote", "--heads", try s.path("origin.git") }));

    try s.call(.@"Git.RemoveRemote", repo, .{ .remote = "origin" });
    try f.call(.@"Git.RemoveRemote", .{ .remote = "origin" });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        try expect(st.remote);
        try std.testing.expectEqualStrings("upstream", st.remoteName.?);
    }

    // Renamed, the remote keeps its branches and the local branch that tracks it, under its new name.
    try s.call(.@"Git.RenameRemote", repo, .{ .remote = "upstream", .name = "up" });
    try f.call(.@"Git.RenameRemote", .{ .remote = "upstream", .name = "up" });
    _ = try s.expectFailure(.@"Git.RenameRemote", repo, .{ .remote = "upstream", .name = "other" });
    try f.fails(.@"Git.RenameRemote", .{ .remote = "upstream", .name = "other" });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        try std.testing.expectEqualStrings("up", st.remoteName.?);
        try expectEqual(1, st.remotes.len);
        try std.testing.expectEqualStrings("up", st.remotes[0].name);
        try std.testing.expectEqualStrings("main", st.remotes[0].trackedBy[0]);
        try std.testing.expectEqualStrings("up", st.remoteBranches[0].remote);
    }
}

/// The remotes' branches of `st` are origin's `names`, in their order, each tracked by `by`.
fn expectRemoteBranches(st: t.Status, names: []const []const u8, by: []const ?[]const u8) !void {
    try expectEqual(names.len, st.remoteBranches.len);
    for (names, by, st.remoteBranches) |name, tracker, got| {
        try std.testing.expectEqualStrings("origin", got.remote);
        try std.testing.expectEqualStrings(name, got.branch);
        if (tracker) |local| {
            try std.testing.expectEqualStrings(local, got.trackedBy.?);
        } else try expectEqual(null, got.trackedBy);
    }
}

test "a remote's branch is made a local branch that tracks it, which a taken name or a gone branch refuses" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = try s.path("origin.git") });
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.call(.@"Git.SetRemote", .{ .remote = "origin", .remoteUrl = "/fake/origin.git" });
    // `topic` is published, and its local branch deleted: the remote's alone is left.
    try s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain });
    try s.call(.@"Git.Branch", repo, .{ .name = "topic" });
    try s.call(.@"Git.Push", repo, .{ .branch = "topic", .kind = .plain });
    try s.call(.@"Git.BranchDelete", repo, .{ .branch = "topic", .deleteRemote = false });
    try f.call(.@"Git.Push", .{ .branch = "main", .kind = .plain });
    try f.call(.@"Git.Branch", .{ .name = "topic" });
    try f.call(.@"Git.Push", .{ .branch = "topic", .kind = .plain });
    try f.call(.@"Git.BranchDelete", .{ .branch = "topic", .deleteRemote = false });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        try expectRemoteBranches(st, &.{ "main", "topic" }, &.{ "main", null });
        for (st.remoteBranches) |b| try expect(!b.head);
    }

    const taken: t.SwitchRequest = .{ .branch = "main", .track = .{ .remote = "origin", .branch = "topic" } };
    _ = try s.expectFailure(.@"Git.Switch", repo, taken);
    try f.fails(.@"Git.Switch", taken);
    const gone: t.SwitchRequest = .{ .branch = "gone", .track = .{ .remote = "origin", .branch = "gone" } };
    _ = try s.expectFailure(.@"Git.Switch", repo, gone);
    try f.fails(.@"Git.Switch", gone);
    const made: t.SwitchRequest = .{ .branch = "topic", .track = .{ .remote = "origin", .branch = "topic" } };
    try s.call(.@"Git.Switch", repo, made);
    try f.call(.@"Git.Switch", made);
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        try std.testing.expectEqualStrings("topic", st.branch);
        try expectEqual(2, st.branches.len);
        try expectEqual(2, st.published.len);
        try expectRemoteBranches(st, &.{ "main", "topic" }, &.{ "main", "topic" });
    }
}

test "a branch that tracks a remote's branch of another name pushes to that branch" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = try s.path("origin.git") });
    try s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain });
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.call(.@"Git.SetRemote", .{ .remote = "origin", .remoteUrl = "/fake/origin.git" });
    try f.call(.@"Git.Push", .{ .branch = "main", .kind = .plain });

    const made: t.SwitchRequest = .{ .branch = "feature", .track = .{ .remote = "origin", .branch = "main" } };
    try s.call(.@"Git.Switch", repo, made);
    try f.call(.@"Git.Switch", made);
    try s.write("work/b.txt", "b\n");
    _ = try s.commit(repo, message("Add b"), &.{"b.txt"});
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    try s.call(.@"Git.Push", repo, .{ .branch = "feature", .kind = .plain });
    try f.call(.@"Git.Push", .{ .branch = "feature", .kind = .plain });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        try expectEqual(0, st.ahead);
        try expect(st.commits[0].pushed);
        try expectRemoteBranches(st, &.{"main"}, &.{"feature"});
    }
}

test "a branch pushed by force elsewhere refuses a push, by force too, until a fetch saw it" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    const origin = try s.path("origin.git");
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = origin });
    try s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain });
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.call(.@"Git.SetRemote", .{ .remote = "origin", .remoteUrl = "/fake/origin.git" });
    try f.call(.@"Git.Push", .{ .branch = "main", .kind = .plain });

    // Someone else writes the commit again and pushes it by force.
    _ = try s.git("", &.{ "clone", "--quiet", origin, "elsewhere" });
    try s.identify("elsewhere");
    try s.write("elsewhere/README.md", "r\n");
    _ = try s.git("elsewhere", &.{ "add", "README.md" });
    _ = try s.git("elsewhere", &.{ "commit", "--quiet", "--amend", "-m", "Rewritten elsewhere" });
    _ = try s.git("elsewhere", &.{ "push", "--quiet", "--force", "origin", "main" });
    try f.world.forcePushedElsewhere("/fake/origin.git", "main");

    try s.write("work/b.txt", "b\n");
    _ = try s.commit(repo, message("Add b"), &.{"b.txt"});
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    for ([_]t.PushKind{ .plain, .force }) |kind| {
        try std.testing.expectError(error.OpFailed, s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = kind }));
        try std.testing.expectEqual(.@"Git.PushRejected", s.failure.?.name);
        try std.testing.expectError(error.Rejected, f.call(.@"Git.Push", .{ .branch = "main", .kind = kind }));
    }
    try s.call(.@"Git.Fetch", repo, .{ .branch = "main" });
    try f.call(.@"Git.Fetch", .{ .branch = "main" });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        try expectEqual(2, st.ahead);
        try expectEqual(1, st.behind);
    }
    try s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = .force });
    try f.call(.@"Git.Push", .{ .branch = "main", .kind = .force });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| try expectEqual(0, st.behind);
}

test "a comparison, a merge and a push of a branch take the branch where a tag has its name" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("work", &.{ "tag", "--annotate", "--message=", "side" });
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "side" });
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = try s.path("origin.git") });
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    try f.call(.@"Git.Tag", .{ .name = "side", .sha = f.head(0) });
    try f.world.makeBranch(f.repo, "side");
    try f.call(.@"Git.Switch", .{ .branch = "side" });
    try f.commit("Add b", &.{.{ .path = "b.txt", .kind = .new }});
    try f.call(.@"Git.Switch", .{ .branch = "main" });
    try f.commit("Add c", &.{.{ .path = "c.txt", .kind = .new }});
    try f.call(.@"Git.SetRemote", .{ .remote = "origin", .remoteUrl = "/fake/origin.git" });

    const real_compared = try s.call(.@"Git.Compare", repo, .{ .branch = "side" });
    const fake_compared = try f.call(.@"Git.Compare", .{ .branch = "side" });
    for ([_]t.Compared{ real_compared, fake_compared }) |compared| {
        try expectEqual(1, compared.ahead.len);
        try std.testing.expectEqualStrings("Add b", compared.behind[0].summary);
    }
    try s.call(.@"Git.Push", repo, .{ .branch = "side", .kind = .plain });
    try f.call(.@"Git.Push", .{ .branch = "side", .kind = .plain });
    try s.call(.@"Git.Merge", repo, .{ .branch = "side", .strategy = .merge });
    try f.call(.@"Git.Merge", .{ .branch = "side", .strategy = .merge });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |st| {
        // git names the branch by its full name in its message.
        try expect(std.mem.endsWith(u8, st.commits[0].summary, "side'"));
        try expect(st.commits[0].merge);
        try std.testing.expectEqualStrings("side", st.published[0]);
    }
}

test "a fetch writes FETCH_HEAD, whose time the status says, and a push writes none" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");
    _ = try s.git("", &.{ "init", "--quiet", "--bare", "origin.git" });
    const f = try Fake.create();
    defer f.destroy();
    try f.commit("Add a", &.{.{ .path = "a.txt", .kind = .new }});
    // 2026-11-17 13:03 UTC, the world's time, which a fetch of the fake is made at.
    f.world.now = 1_794_920_580 * std.time.ms_per_s;

    try s.call(.@"Git.SetRemote", repo, .{ .remote = "origin", .remoteUrl = try s.path("origin.git") });
    try f.call(.@"Git.SetRemote", .{ .remote = "origin", .remoteUrl = "/fake/origin.git" });
    try s.call(.@"Git.Push", repo, .{ .branch = "main", .kind = .plain });
    try f.call(.@"Git.Push", .{ .branch = "main", .kind = .plain });
    try expectEqual(null, (try s.status(repo)).lastFetched);
    try expectEqual(null, (try f.status()).lastFetched);

    try s.call(.@"Git.Fetch", repo, .{ .branch = "main" });
    try f.call(.@"Git.Fetch", .{ .branch = "main" });
    try expect((try s.status(repo)).lastFetched != null);
    try expectEqual(1_794_920_580, (try f.status()).lastFetched.?);
}

/// What the status says of `f.txt`: its change, whether it is conflicted, and whether it is
/// among the files resolved.
fn conflictedFile(a: Allocator, st: t.Status) ![]const u8 {
    var change: []const u8 = "-";
    for (st.changes) |c| if (std.mem.eql(u8, c.path, "f.txt")) {
        change = @tagName(c.kind);
    };
    var resolved = false;
    for (st.resolved) |path| resolved = resolved or std.mem.eql(u8, path, "f.txt");
    return a.print("{s} conflicted:{} resolved:{} {?t}", .{ change, st.conflicted("f.txt"), resolved, st.operation });
}

test "the model's time is the one it held or one the world gave since" {
    // Of the fake alone: the time a run of `Clock.Minute` posts is the world's.
    const f = try Fake.create();
    defer f.destroy();
    var prng: std.Random.DefaultPrng = .init(1);
    // The time the core was started at is the model's first.
    const started = f.app.shared.now;
    try expect(f.world.holdTime(started, false));
    try f.world.tick(prng.random());
    const first = f.world.now;
    // Given and not delivered, and none after it: the model holds the time it started at still.
    try expect(f.world.holdTime(started, false));
    try f.world.tick(prng.random());
    const second = f.world.now;
    try expect(first != second);
    // The second reaches the core, and the first can't any more, nor the time it started at.
    try expect(f.world.holdTime(second, false));
    try expect(!f.world.holdTime(first, false));
    try expect(started == second or !f.world.holdTime(started, false));
    // A time the world never gave is not the model's.
    try expect(!f.world.holdTime(second + 1, false));
    // Once the world gave a later time, the one held is accepted still, and so is the later one.
    try f.world.tick(prng.random());
    const third = f.world.now;
    try expect(third != second);
    try expect(f.world.holdTime(second, false));
    // Where the newest reached the core, the one held is not the model's, but the newest is, and
    // is held from then on.
    try expect(!f.world.holdTime(second, true));
    try expect(f.world.holdTime(third, true));
    try expect(f.world.holdTime(third, false));
    try expect(!f.world.holdTime(second, false));
}

/// What a series of patches does after its first, which conflicted, was resolved to its side and
/// continued: the next patch doesn't apply, conflicts, or applies and ends the series.
const NextPatch = enum { not_applied, conflicts, applies };

/// A series of patches: a `git am --3way`, or a `git rebase --apply`, which falls back to a
/// three-way merge too.
const Series = enum { am, rebase };

/// A repository whose `series` of two patches stopped at its first, which conflicts in `a.txt`:
/// the branch `topic` changes `a.txt`, then `o.txt` as `next` says, and main changes `a.txt`,
/// and `o.txt` so that the second patch doesn't apply (a change of the mode alone of a file main
/// deleted, `test/rebase_apply_stop_test.zig`) or conflicts.
fn stopAtFirstPatch(s: *Sandbox, series: Series, next: NextPatch) ![]const u8 {
    const repo = try s.init("work");
    try s.write("work/a.txt", "base\n");
    try s.write("work/o.txt", "base\n");
    _ = try s.git("work", &.{ "add", "." });
    _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Base" });
    _ = try s.git("work", &.{ "switch", "--quiet", "-c", "topic" });
    try s.commitFile("work", "a.txt", "theirs\n", "Change a");
    switch (next) {
        .not_applied => {
            _ = try s.git("work", &.{ "update-index", "--chmod=+x", "--", "o.txt" });
            _ = try s.git("work", &.{ "commit", "--quiet", "-m", "Make o executable" });
            _ = try s.git("work", &.{ "checkout", "--quiet", "--", "o.txt" });
        },
        .conflicts => try s.commitFile("work", "o.txt", "theirs\n", "Change o"),
        .applies => try s.commitFile("work", "e.txt", "e\n", "Add e"),
    }
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    try s.write("work/a.txt", "ours\n");
    switch (next) {
        .not_applied => _ = try s.git("work", &.{ "rm", "--quiet", "--", "o.txt" }),
        .conflicts => try s.write("work/o.txt", "ours\n"),
        .applies => {},
    }
    _ = try s.git("work", &.{ "commit", "--quiet", "--all", "-m", "Ours" });
    switch (series) {
        .am => {
            const out = try s.git("work", &.{ "format-patch", "-o", "../patches", "main..topic" });
            var args: std.ArrayList([]const u8) = .empty;
            try args.appendSlice(s.arena(), &.{ "am", "--quiet", "--3way" });
            var names = std.mem.tokenizeScalar(u8, out, '\n');
            while (names.next()) |name| try args.append(s.arena(), name);
            try s.gitFails("work", args.items);
        },
        .rebase => {
            _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
            try s.gitFails("work", &.{ "rebase", "--quiet", "--apply", "main" });
        },
    }
    return repo;
}

/// What the status says of a series: what waits, whether its patch is not applied, how many files
/// are conflicted, and how many resolved.
fn seriesState(a: Allocator, st: t.Status) ![]const u8 {
    return a.print("{?t} not-applied:{} conflicts:{d} resolved:{d}", .{
        st.operation,
        st.patchNotApplied,
        st.conflicts.len,
        st.resolved.len,
    });
}

test "a series continued past a conflict resolved keeps it resolved where the next patch is not applied" {
    // Surprising: git keeps the conflict of the file resolved past the commit of its patch, and
    // the status names it at the next patch where that one is not applied, as git writes no index
    // there; a next patch that conflicts forgets it, as each stop at a conflict does
    // (`test/resolve_undo_test.zig`).
    const expected = [_]struct { Series, NextPatch, []const u8, []const u8 }{
        .{ .am, .not_applied, "am not-applied:true conflicts:0 resolved:1", "a.txt" },
        .{ .am, .conflicts, "am not-applied:false conflicts:1 resolved:0", "-" },
        .{ .am, .applies, "null not-applied:false conflicts:0 resolved:0", "a.txt" },
        .{ .rebase, .not_applied, "rebase not-applied:true conflicts:0 resolved:1", "a.txt" },
        .{ .rebase, .conflicts, "rebase not-applied:false conflicts:1 resolved:0", "-" },
        .{ .rebase, .applies, "null not-applied:false conflicts:0 resolved:0", "a.txt" },
    };
    for (expected) |case| {
        const series, const next, const state, const held = case;
        errdefer std.debug.print("{t} {t}\n", .{ series, next });
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try stopAtFirstPatch(s, series, next);
        try s.call(.@"Git.ResolveFile", repo, .{ .path = "a.txt", .choice = .incoming });
        // The continue commits the first patch, and is done wherever the next stops (ADR 0187).
        try s.call(.@"Git.Continue", repo, {});
        const real = try seriesState(s.arena(), try s.status(repo));
        try std.testing.expectEqualStrings(state, real);
        // What git holds, whether the status names it or not.
        const undo = try s.git("work", &.{ "ls-files", "--resolve-undo" });
        try std.testing.expectEqualStrings(held, if (std.mem.find(u8, undo, "\ta.txt\n") != null) "a.txt" else "-");

        // The fake, stopped the same way: at a first patch it skipped, then at the one that
        // conflicts.
        const f = try Fake.create();
        defer f.destroy();
        try f.commit("Base", &.{.{ .path = "app.js", .kind = .new }});
        const left = [_]fake.Patch{
            .{ .subject = "Change a", .does = .conflicts },
            switch (next) {
                .not_applied => .{ .subject = "Make o executable", .does = .notApplied, .path = "o.txt" },
                .conflicts => .{ .subject = "Change o", .does = .conflicts },
                .applies => .{ .subject = "Add e", .does = .adds, .path = "e.txt" },
            },
        };
        try f.world.stopNotApplied(f.repo, if (series == .am) .am else .rebase, "Skipped", &left);
        try f.call(.@"Git.Skip", {});
        const conflict = f.repo.conflicts.items[0].path;
        f.repo.conflicts.items[0].head = .modified;
        f.repo.conflicts.items[0].incoming = .modified;
        try f.call(.@"Git.ResolveFile", .{ .path = conflict, .choice = .incoming });
        try f.call(.@"Git.Continue", {});
        try std.testing.expectEqualStrings(real, try seriesState(f.arena(), try f.status()));
    }
}

test "a conflicted file added, or set to the last commit, is resolved as git does, and committed so" {
    const resolve_undo = @import("resolve_undo_test.zig");
    for (std.enums.values(resolve_undo.Kind)) |kind| for (std.enums.values(resolve_undo.Indexing)) |how| {
        const s = try Sandbox.create();
        defer s.destroy();
        const repo = try resolve_undo.makeConflict(s, .merge, kind);
        const f = try Fake.create();
        defer f.destroy();
        // The merge stopped at the conflict: the last commit has the file where our side does.
        const sides = kind.sides();
        if (sides.ours != null) try f.commit("Ours", &.{.{ .path = "f.txt", .kind = .new }});
        const side = struct {
            fn of(base: ?[]const u8, side: ?[]const u8) t.SideChange {
                return if (side == null) .deleted else if (base == null) .added else .modified;
            }
        }.of;
        f.repo.operation = .merge;
        try f.repo.conflicts.append(f.arena(), .{
            .path = "f.txt",
            .head = side(sides.base, sides.ours),
            .incoming = side(sides.base, sides.theirs),
        });
        try f.change(&.{.{ .path = "f.txt", .kind = .modified }});
        // Where their side deleted the file, the working tree holds ours, the last commit's.
        if (sides.theirs == null) if (try f.world.headText(f.arena(), f.repo, "f.txt")) |ours|
            try f.world.setWorking(f.repo, "f.txt", ours);
        try std.testing.expectEqualStrings(
            try conflictedFile(s.arena(), try s.status(repo)),
            try conflictedFile(s.arena(), try f.status()),
        );

        switch (how) {
            .add => {
                try s.call(.@"Git.Add", repo, .{ .paths = &.{"f.txt"} });
                try f.call(.@"Git.Add", .{ .paths = &.{"f.txt"} });
            },
            .add_all => {
                try s.call(.@"Git.Add", repo, .{ .paths = &.{} });
                try f.call(.@"Git.Add", .{ .paths = &.{} });
            },
            .reset => {
                try s.call(.@"Git.ResetIndex", repo, .{ .path = "f.txt" });
                try f.call(.@"Git.ResetIndex", .{ .path = "f.txt" });
            },
            .reset_all => {
                try s.call(.@"Git.ResetIndex", repo, .{});
                try f.call(.@"Git.ResetIndex", .{});
            },
        }
        const real = try conflictedFile(s.arena(), try s.status(repo));
        std.testing.expectEqualStrings(real, try conflictedFile(s.arena(), try f.status())) catch |e| {
            std.debug.print("{t} {t}\n", .{ kind, how });
            return e;
        };
        // The commit holds what the index does: the file added, or the last commit's.
        try s.call(.@"Git.Commit", repo, message("Merged"));
        try f.call(.@"Git.Commit", message("Merged"));
        const committed = try conflictedFile(s.arena(), try s.status(repo));
        std.testing.expectEqualStrings(committed, try conflictedFile(s.arena(), try f.status())) catch |e| {
            std.debug.print("{t} {t}, committed\n", .{ kind, how });
            return e;
        };
    };
}

test "the fake kills, when it is told to stop, what the executors kill" {
    // Of the fake against the executors' table, with no command run.
    const executors = @import("gitdesk_core").exec;
    const commands = @import("fake_git/commands.zig");
    inline for (comptime std.enums.values(M.Effect)) |effect| {
        const killed = comptime executors.stoppingOf(effect) == .killed;
        std.testing.expectEqual(killed, commands.killedWhenStopped(effect)) catch |e| {
            std.debug.print("{t}\n", .{effect});
            return e;
        };
    }
}
