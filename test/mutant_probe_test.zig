//! A probe for a planted fault: explores GitDesk with swarm testing off and on, each seed on a
//! thread of its own, and prints for each seed whether it found a violation and in how many
//! rounds. `tools/mutants.sh` runs it on the app core with one fault planted (`tools/mutate.zig`).

const std = @import("std");
const uim = @import("uim");
const options = @import("probe_options");
const world = @import("gitdesk_world.zig");
const S = world.S;

const seeds = [_]u64{ 2, 3, 4 };

const Setup = struct { name: []const u8, swarm: uim.sim.Swarm };
const setups = [_]Setup{
    .{ .name = "off", .swarm = .off },
    .{ .name = "on", .swarm = .{} },
};

test "probe" {
    var safe: std.heap.SafeAllocator = .init(std.heap.page_allocator, .{ .stack_trace_frames = 0 });
    const gpa = safe.allocator();
    const io = std.testing.io;
    const maker: world.Maker = .{};
    for (setups) |setup| {
        const began = std.Io.Timestamp.now(io, .awake);
        const found = try S.explore(gpa, io, &maker, &seeds, .{
            .rounds = options.rounds,
            .messages = 100,
            .swarm = setup.swarm,
        });
        defer found.deinit();
        const ms = @divTrunc(began.durationTo(std.Io.Timestamp.now(io, .awake)).nanoseconds, std.time.ns_per_ms);
        var killed: usize = 0;
        for (found.coverage.explorations) |e| {
            const stopped = e.rounds < options.rounds;
            killed += @intFromBool(stopped);
            std.debug.print("PROBE swarm={s} seed={d} found={} rounds={d}\n", .{
                setup.name, e.seed, stopped, e.rounds,
            });
        }
        const problem = if (found.violation) |v| v.problem else "";
        const line = std.mem.sliceTo(problem, '\n');
        std.debug.print("PROBE swarm={s} killed={d}/{d} ms={d} problem={s}\n", .{
            setup.name, killed, seeds.len, ms, line[0..@min(line.len, 160)],
        });
    }
}
