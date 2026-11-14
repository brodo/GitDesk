//! Simulates GitDesk: random sessions of the app core against the fake git,
//! with the invariants checked after every message
//! (docs/architecture.md, section 5.1).

const std = @import("std");
const world = @import("gitdesk_world.zig");
const S = world.S;

/// How many seeds `zig build test` runs, and how many messages each sends.
const seeds = 30;
const steps = 300;

test "random sessions keep GitDesk's invariants" {
    const gpa = std.testing.allocator;
    const maker: world.Maker = .{ .gpa = gpa };
    for (0..seeds) |seed| {
        const found = try S.simulate(gpa, &maker, seed, steps) orelse continue;
        const short = try S.shrink(gpa, &maker, found, 400);
        defer short.deinit();
        std.debug.print("{f}\n  the shortest session found has {d} messages:\n", .{ short, short.log.len });
        for (short.log) |line| std.debug.print("  {s}\n", .{line});
        return error.TestUnexpectedViolation;
    }
}
