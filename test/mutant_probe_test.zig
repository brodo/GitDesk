//! A probe for a planted fault: runs the exploration of `zig build test` with a budget of its own,
//! and the sessions through a host of test/hosted_simulation_test.zig, and prints whether each
//! found a violation. `tools/mutants.sh` runs it on the app core with one fault planted
//! (`tools/mutate.zig`).

const std = @import("std");
const uim = @import("uim");
const options = @import("probe_options");
const world = @import("gitdesk_world.zig");
const S = world.S;

/// The seeds and the budget of the exploration of `zig build test` (test/simulation_test.zig),
/// with the messages of each seed set by `-Dprobe-messages`.
const seeds = [_]u64{ 2, 3, 4, 5 };
const budget: S.Budget = .{ .rounds = 20_000, .messages = 100, .total_messages = options.messages };

/// The sessions of test/hosted_simulation_test.zig.
const hosted_sessions = 128;
const hosted_budget = 400;

test "probe" {
    if (!uim.sim.Scheduled.supported) return error.SkipZigTest;
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{ .stack_trace_frames = 0 });
    const gpa = safe.allocator();
    const io = std.testing.io;
    var histories: world.Histories = .{};
    defer histories.deinit();
    const maker: world.Maker = .{ .histories = &histories };

    {
        const began = std.Io.Timestamp.now(io, .awake);
        const found = try S.exploreScheduled(gpa, io, &maker, &seeds, budget);
        defer found.deinit();
        const ms = @divTrunc(began.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds, std.time.ns_per_ms);
        var messages: usize = 0;
        for (found.coverage.explorations) |e| messages += e.messages;
        const seed: ?u64 = if (found.violation) |v| (if (v.round) |r| r.seed else v.seed) else null;
        const problem = if (found.violation) |v| v.problem else "";
        const line = std.mem.sliceTo(problem, '\n');
        std.debug.print("PROBE explore killed={} seed={?d} messages={d} ms={d} problem={s}\n", .{
            found.violation != null, seed, messages, ms, line[0..@min(line.len, 160)],
        });
    }
    {
        const began = std.Io.Timestamp.now(io, .awake);
        var killed: usize = 0;
        var first: ?u64 = null;
        var problem: [160]u8 = undefined;
        var problem_len: usize = 0;
        for (1..hosted_sessions + 1) |seed| {
            const course = try S.courseScheduled(gpa, &maker, seed, hosted_budget);
            defer course.deinit();
            const said = course.problem orelse continue;
            killed += 1;
            if (first != null) continue;
            first = seed;
            const line = std.mem.sliceTo(said, '\n');
            problem_len = @min(line.len, problem.len);
            @memcpy(problem[0..problem_len], line[0..problem_len]);
        }
        const ms = @divTrunc(began.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds, std.time.ns_per_ms);
        std.debug.print("PROBE hosted killed={d}/{d} first={?d} ms={d} problem={s}\n", .{
            killed, hosted_sessions, first, ms, problem[0..problem_len],
        });
    }
}
