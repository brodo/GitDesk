//! Explores GitDesk: rounds of the app core against the fake git, each from a
//! prefix that reached something new, with the invariants checked after every
//! message (docs/architecture.md, section 5.1). The test fails on a violation,
//! on a point no round reached that it does not accept, and on a point a round
//! reached that it says none can.

const std = @import("std");
const world = @import("gitdesk_world.zig");
const S = world.S;
const Point = S.Point;

/// The seed of the exploration `zig build test` runs, and its budget.
const seed = 2;
const budget: S.Budget = .{ .rounds = 4000, .messages = 80 };

/// The points no round can reach, by why. One that a round reaches fails the test. The fake
/// git keeps none from the app core.
const never = [_]Point{
    // A merge and a cherry-pick check their form again as their request is built, but each is
    // made from its dialog only by a submit that needs the form valid, in the same message and on
    // the same model, or by an action that submits no form: no confirmation comes between.
    .{ .op_error = .{ .op = .@"Op.Merge", .@"error" = .@"Form.Invalid" } },
    .{ .op_error = .{ .op = .@"Op.CherryPick", .@"error" = .@"Form.Invalid" } },
    // The app core gives each source one request, an interval or the folder of the working tree
    // open, so none is on twice at once
    // (docs/adr/0156-the-machine-names-its-sources-and-the-host-runs-them.md).
    .{ .source_twice = .@"Fetch.Due" },
    .{ .source_twice = .@"Folder.Watch" },
    .{ .source_twice = .@"Clock.Minute" },
    // A report is late for a step its call has left only while the call is at a later step
    // (docs/adr/0161-an-effect-asked-for-has-its-number-in-its-call.md). These effects are the last
    // step of every call that asks for them: the one effect of their operation, the saved state
    // naming what a call opens, which only the reads after its status could follow and none of
    // those operations reads one, and what ends the welcome and the settings.
    .{ .stale = .@"State.Welcomed" },
    .{ .stale = .@"State.Open" },
    .{ .stale = .@"State.Settings" },
    .{ .stale = .@"Notifications.RequestPermission" },
    .{ .stale = .@"Updates.Check" },
    .{ .stale = .@"CLI.Install" },
    .{ .stale = .@"External.Open" },
    .{ .stale = .@"Clipboard.Copy" },
    .{ .stale = .@"Git.RepositorySettings" },
};

/// The points the test accepts as not reached.
const accepted = never ++ unreached;

/// Points no round of this budget reached, though nothing found keeps the fake
/// git from them. A round may reach one: which of them a budget reaches changes
/// with the app core, the machine, the simulator and the fake git.
const unreached = [_]Point{
    // The menu of the gutter opens only while no operation waits, whose lines can be picked
    // (docs/adr/0112-the-next-commit-includes-lines-of-a-file.md): the conflicts are viewed
    // from it only once a change from outside stops at a conflict while it is open.
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"conflicts.view" } },
    // The tag of a commit is copied from the menu of the gutter only while that menu is open over
    // the diff of a commit with a tag, in the history
    // (docs/adr/0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md).
    .{ .action = .{ .view = .DiffGutterContextMenu, .action = .@"commit.copyTag" } },
    // A commit confirmed under the dialog that warns of changes the filter hides, whose message is
    // no longer valid by then (docs/adr/0093-a-confirmation-closes-when-the-form-under-it-is-no-longer-valid.md).
    .{ .op_error = .{ .op = .@"Op.Commit", .@"error" = .@"Form.Invalid" } },
    // Lines are applied by a commit or a discard of lines picked in the diff's gutter, which a
    // round reaches only once it loaded a diff, picked lines of it and committed or discarded them.
    .{ .asked = .@"Git.Apply" },
    .{ .result = .@"Git.Apply" },
    .{ .failed = .@"Git.Apply" },
    .{ .stale = .@"Git.Apply" },
    // A worktree is removed without its confirmation only once a confirmation's box or the
    // settings turned that prompt off, and then from the menu of a worktree that can be removed.
    .{ .otherwise = .@"Prompt.RemoveWorktree" },
    // The step that forgets a repository's state is left behind only by a call that ends before
    // it, and is refused when its answer comes
    // (docs/adr/0161-an-effect-asked-for-has-its-number-in-its-call.md).
    .{ .stale = .@"State.Forget" },
    // The saved name of a renamed repository fails only where a round draws a failure for it,
    // among the errors an exploration tries on each effect.
    .{ .failed = .@"State.Rename" },
    // An amend ends only where a round begins one from the menu of the last commit, edits a
    // message that is valid and commits it before anything else replaces the form.
    .{ .ended = .@"Op.AmendCommit" },
};

fn isAccepted(p: Point) bool {
    for (accepted) |a| if (std.meta.eql(a, p)) return true;
    return false;
}

test "the accepted points are points of the machine, each once" {
    for (accepted, 0..) |a, i| {
        const known = for (S.points) |p| {
            if (std.meta.eql(a, p)) break true;
        } else false;
        if (!known) std.debug.print("not a point of the machine: {f}\n", .{a});
        try std.testing.expect(known);
        for (accepted[0..i]) |b| try std.testing.expect(!std.meta.eql(a, b));
    }
}

test "a change from outside spares the worktree a switch is opening" {
    const journey = @import("journey.zig");
    const j = try journey.Journey.start(.{});
    defer j.destroy();
    var git: world.World = try .init(std.testing.allocator, j.app);
    defer git.deinit();
    git.runtime = j.rt;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // The ordinary state has the worktrees /r/wt-1 and /r/wt-2; the app opens the newest. Its
    // status is read, and the saved state doesn't name it yet.
    const listed = [_]journey.t.WorktreeInfo{
        .{ .path = journey.demo, .branch = "main", .head = "b2", .main = true },
        .{ .path = "/r/wt-2", .head = "b2" },
    };
    j.notify(.{ .status = j.status(.{ .worktrees = &listed }) });
    j.send(.@"worktreeList.toggle", {});
    j.send(.@"worktree.select", .{ .worktree = "/r/wt-2" });
    try j.answer(.@"Op.SwitchWorktree", .{ .@"Git.Status" = j.status(.{ .repository = "/r/wt-2" }) });
    try std.testing.expect(git.opening(a, "/r/wt-2"));
    // A terminal adds a worktree while there are fewer than two, and else removes the newest.
    var removes: u64 = 0;
    while (true) : (removes += 1) {
        var drawn: std.Random.DefaultPrng = .init(removes);
        if (drawn.random().uintLessThan(u8, 18) == 11) break;
    }
    var prng: std.Random.DefaultPrng = .init(removes);
    try git.changeOutside(a, git.find("/r/gitdesk-ux-test").?, prng.random());
    try std.testing.expect(git.find("/r/wt-2") != null);
    try j.answer(.@"Op.SwitchWorktree", .{ .@"State.Open" = {} });
    try std.testing.expectEqualStrings("/r/wt-2", j.app.workTree().?);
}

test "an exploration keeps GitDesk's invariants and reaches every point but the accepted ones" {
    // The testing allocator records a stack trace with every allocation, which costs more than the
    // messages do. This one checks the same without the traces.
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{ .stack_trace_frames = 0 });
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("the exploration leaked");
    const gpa = safe.allocator();
    const maker: world.Maker = .{ .gpa = gpa };
    const found = try S.explore(gpa, &maker, seed, budget);
    defer found.coverage.deinit();
    if (found.violation) |v| {
        const short = try S.shrink(gpa, &maker, v, 400);
        defer short.deinit();
        std.debug.print("{f}\n  the shortest session found has {d} messages:\n", .{ short, short.log.len });
        for (short.log) |line| std.debug.print("  {s}\n", .{line});
        return error.TestUnexpectedViolation;
    }

    var wrong = false;
    for (found.coverage.missed) |p| if (!isAccepted(p)) {
        if (!wrong) std.debug.print("points no round reached, which the test doesn't accept:\n", .{});
        wrong = true;
        std.debug.print("    {f},\n", .{p});
    };
    var reached = false;
    for (never) |p| if (found.coverage.has(p)) {
        if (!reached) std.debug.print("points a round reached, which the test says none can:\n", .{});
        reached = true;
        std.debug.print("    {f},\n", .{p});
    };
    if (wrong or reached) {
        std.debug.print("{d} points, {d} reached\n", .{ S.points.len, found.coverage.reached.len });
        return error.TestUnexpectedCoverage;
    }
}
