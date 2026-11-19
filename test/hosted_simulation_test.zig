//! Random sessions of GitDesk through `uim.Host`, with the fake git as the executor of every
//! effect, on the host's threads (docs/architecture.md, section 5.1;
//! docs/adr/0201-a-random-session-runs-through-the-host-with-the-world-on-its-threads.md): the
//! generic invariants and GitDesk's after every event, in the orders the threads take. A violation
//! prints the session's history, and what its replay finds.

const std = @import("std");
const world = @import("gitdesk_world.zig");
const S = world.S;

/// The seeds of the sessions, 1 to `sessions`, and how many messages each chooses before it
/// sends a quit of its own. A session chooses `app.quit` once in `quit_weight` sends of an action
/// (docs/adr/0202-a-session-through-the-host-quits-now-and-then.md): it runs a few hundred
/// messages, and some reach their budget.
const sessions = 128;
const budget = 400;

test "sessions through the host keep GitDesk's invariants" {
    // As the exploration does, without a stack trace for each allocation.
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{ .stack_trace_frames = 0 });
    defer std.testing.expectEqual(0, safe.deinit()) catch @panic("a session through the host leaked");
    const gpa = safe.allocator();
    const maker: world.Maker = .{};
    for (1..sessions + 1) |seed| {
        const found = try S.simulateHosted(gpa, std.testing.io, &maker, seed, budget) orelse continue;
        defer found.deinit();
        std.debug.print("{f}\n", .{found});
        const again = try S.replayHosted(gpa, &maker, found.history);
        defer if (again) |v| v.deinit();
        std.debug.print("replayed: {s}\n", .{if (again) |v| v.problem else "no violation"});
        return error.TestUnexpectedViolation;
    }
}
