//! The fake git of the simulation (gitdesk_world.zig) against real git: each
//! test takes a repository of each through the same effects, as the app core
//! asks for them, and expects the same outcome of both, where the fake models
//! it. Real git runs in a sandbox (sandbox.zig).

const std = @import("std");
const Allocator = std.mem.Allocator;
const gitdesk_app = @import("gitdesk_app");
const M = gitdesk_app.M;
const fake = @import("gitdesk_world.zig");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const t = sandbox.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectChanges = sandbox.expectChanges;

/// A commit with `summary` and nothing else to it.
fn message(summary: []const u8) t.CommitMessage {
    return .{ .summary = summary, .description = "", .amend = false, .allowEmpty = false, .options = &.{} };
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
        f.app = gitdesk_app.App.create(gpa);
        errdefer f.app.destroy();
        f.world = try .init(gpa, f.app);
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

    fn call(f: *Fake, comptime effect: M.Effect, request: M.RequestOf(effect)) !M.ResultOf(effect) {
        return f.world.perform(f.arena(), effect, f.path, request);
    }

    fn fails(f: *Fake, comptime effect: M.Effect, request: M.RequestOf(effect)) !void {
        try std.testing.expectError(error.Failed, f.call(effect, request));
    }

    /// The working tree has `changes`.
    fn change(f: *Fake, changes: []const t.Change) !void {
        for (changes) |c| try f.repo.changes.append(f.arena(), c);
    }

    /// `changes` are made and committed, as the app core asks for a commit of them.
    fn commit(f: *Fake, summary: []const u8, changes: []const t.Change) !void {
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
        return f.repo.commits.items[back].sha;
    }
};

fn revParse(s: *Sandbox, rev: []const u8) ![]const u8 {
    return std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "--verify", rev }), "\n");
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

    const Case = struct { span: [2]usize, files: []const t.Change };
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
        const of_real = try s.call(.@"Git.Diff", repo, .{ .plain = .{ .commits = .{ .shas = shas } } });
        try expectChanges(case.files, of_real.files);
        const fake_shas = faked[case.span[0]..case.span[1]];
        const of_fake = try f.call(.@"Git.Diff", .{ .plain = .{ .commits = .{ .shas = fake_shas } } });
        try expectChanges(case.files, of_fake.files);
    }
}

test "stashes lie one above the other, list their tracked files first, and a drop without one fails" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "b.txt", "b\n", "Add b");
    const f = try Fake.create();
    defer f.destroy();

    try s.write("work/b.txt", "first\n");
    try s.call(.@"Git.StashPush", repo, {});
    try f.change(&.{.{ .path = "b.txt", .kind = .modified }});
    try f.call(.@"Git.StashPush", {});

    // An untracked file whose path comes first is listed after the tracked one.
    try s.write("work/b.txt", "second\n");
    try s.write("work/a.txt", "a\n");
    try s.call(.@"Git.StashPush", repo, {});
    try f.change(&.{ .{ .path = "a.txt", .kind = .new }, .{ .path = "b.txt", .kind = .modified } });
    try f.call(.@"Git.StashPush", {});
    const listed: []const t.Change = &.{ .{ .path = "b.txt", .kind = .modified }, .{ .path = "a.txt", .kind = .new } };
    try expectChanges(listed, (try s.status(repo)).stashFiles);
    try expectChanges(listed, (try f.status()).stashFiles);

    // A drop leaves the stash below it.
    try s.call(.@"Git.StashDrop", repo, {});
    try f.call(.@"Git.StashDrop", {});
    for ([_]t.Status{ try s.status(repo), try f.status() }) |after| {
        try expect(after.stash);
        try expectChanges(&.{.{ .path = "b.txt", .kind = .modified }}, after.stashFiles);
    }

    try s.call(.@"Git.StashPop", repo, {});
    try f.call(.@"Git.StashPop", {});
    try expect(!(try s.status(repo)).stash);
    try expect(!(try f.status()).stash);
    _ = try s.expectFailure(.@"Git.StashDrop", repo, {});
    try f.fails(.@"Git.StashDrop", {});
    _ = try s.expectFailure(.@"Git.StashPop", repo, {});
    try f.fails(.@"Git.StashPop", {});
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
    _ = try s.expectFailure(.@"Git.Squash", repo, .{ .shas = real_shas, .onto = try revParse(s, "HEAD~2") });
    try f.fails(.@"Git.Squash", .{ .shas = &.{f.head(1)}, .onto = f.head(2) });

    try std.testing.expectEqualStrings(real_head, try revParse(s, "HEAD"));
    try std.testing.expectEqualStrings("Add c", f.repo.commits.items[0].summary);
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
    try f.commit("Add c", &.{.{ .path = "c.txt", .kind = .new }});
    try f.commit("Merge side", &.{.{ .path = "b.txt", .kind = .new }});
    f.repo.commits.items[0].merge = true; // as a commit of two parents
    try f.commit("Add d", &.{.{ .path = "d.txt", .kind = .new }});
    try f.commit("Add e", &.{.{ .path = "e.txt", .kind = .new }});
    const faked = [_][]const u8{ f.head(0), f.head(1), f.head(2) };
    const fake_c = f.head(3);

    for ([_]t.Status{ try s.status(repo), try f.status() }) |listed| {
        for (listed.commits, 0..) |commit, i| try expectEqual(i == 2, commit.merge);
    }

    // Moved just after a commit before the merge, or squashed into the merge, it is written again.
    _ = try s.expectFailure(.@"Git.Reorder", repo, .{ .shas = real[0..1], .onto = real_c });
    try f.fails(.@"Git.Reorder", .{ .shas = faked[0..1], .onto = fake_c });
    _ = try s.expectFailure(.@"Git.Squash", repo, .{ .shas = real[1..2], .onto = real[2] });
    try f.fails(.@"Git.Squash", .{ .shas = faked[1..2], .onto = faked[2] });

    // Moved just after the merge, only the commits after it are written again.
    try s.call(.@"Git.Reorder", repo, .{ .shas = real[0..1], .onto = real[2] });
    try f.call(.@"Git.Reorder", .{ .shas = faked[0..1], .onto = faked[2] });
    for ([_]t.Status{ try s.status(repo), try f.status() }) |after| {
        try std.testing.expectEqualStrings("Add d", after.commits[0].summary);
        try std.testing.expectEqualStrings("Add e", after.commits[1].summary);
        try expect(after.commits[2].merge);
    }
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
