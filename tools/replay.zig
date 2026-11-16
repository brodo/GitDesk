//! gitdesk-replay: replays the log of a session a shell recorded, and says
//! where it ended.
//!
//!     zig build replay -- <log file>
//!
//! The log is the text `gd_recorded` hands a shell (ADR 0074): every message
//! the runtime received, the outcome of each effect among them. The replay
//! hands the messages to a fresh runtime on a fresh app core, one at a time,
//! with the library's `MessageLog(M).replay`, and runs no effect, so it needs
//! no git, no repository and no folder of the app's state: the core's
//! settings name only what the executors use, and the replay has none
//! ([ADR 0080](../docs/adr/0080-the-macos-shell-records-to-a-file-and-a-tool-replays-a-log-on-the-app-core.md)).
//!
//! It prints how many messages it replayed and how many the runtime refused,
//! the first refused one with its reason, the event the last message led
//! to, the views that are open and the call the machine waits for. It exits
//! with 1 if the file can't be read or holds no log of GitDesk's machine.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
const App = gitdesk_app.App;
const M = gitdesk_app.M;
const Rt = gitdesk_app.Rt;
const must = uim.must;

pub const Log = uim.MessageLog(M);

const usage = "usage: zig build replay -- <log file>\n";

/// A log replayed on a fresh app core, and what its messages led to.
pub const Replay = struct {
    gpa: Allocator,
    /// Holds the copies of what the runtime's events said.
    arena: std.heap.ArenaAllocator,
    app: *App,
    rt: *Rt,
    /// How many messages the log holds.
    messages: usize = 0,
    /// How many of them the runtime refused.
    refused: usize = 0,
    /// The first message the runtime refused.
    first_refused: ?Refusal = null,
    /// The event the last message led to; null for an empty log.
    last: ?std.meta.Tag(Rt.Event) = null,
    /// Why the machine broke, if it did.
    failed: ?@FieldType(Rt.Event, "failed") = null,

    pub const Refusal = struct {
        /// Its place in the log, from 0.
        index: usize,
        /// The message as the log has it.
        input: []const u8,
        rejected: Rt.Rejected,
    };

    /// Replays `log`, one message at a time, on a fresh runtime on a fresh
    /// app core, made as a shell's core makes them.
    pub fn run(gpa: Allocator, log: *const Log) *Replay {
        const replay = must(gpa.create(Replay));
        const app = App.create(gpa);
        replay.* = .{ .gpa = gpa, .arena = .init(gpa), .app = app, .rt = Rt.create(gpa, .of(app)) };
        const a = replay.arena.allocator();
        var one: Log = .init(gpa);
        defer one.deinit();
        for (log.inputs.items, 0..) |input, index| {
            one.inputs.clearRetainingCapacity();
            one.add(input);
            const event = one.replay(replay.rt).?;
            replay.messages += 1;
            replay.last = std.meta.activeTag(event);
            switch (event) {
                .rejected => |rejected| {
                    replay.refused += 1;
                    if (replay.first_refused == null) replay.first_refused = .{
                        .index = index,
                        .input = must(std.json.Stringify.valueAlloc(a, input, .{})),
                        .rejected = uim.typed.clone(a, rejected),
                    };
                },
                .failed => |failed| replay.failed = uim.typed.clone(a, failed),
                else => {},
            }
        }
        return replay;
    }

    pub fn destroy(replay: *Replay) void {
        replay.rt.destroy();
        replay.app.destroy();
        replay.arena.deinit();
        replay.gpa.destroy(replay);
    }

    /// The open views, the bottom one first, in `a`.
    pub fn views(replay: *const Replay, a: Allocator) []const M.View {
        const out = must(a.alloc(M.View, replay.rt.depth()));
        for (out, 0..) |*view, i| view.* = replay.rt.frameAt(i).view;
        return out;
    }

    /// Writes where the replay ended.
    pub fn report(replay: *Replay, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("replayed {d} messages, {d} refused\n", .{ replay.messages, replay.refused });
        if (replay.first_refused) |r| {
            try w.print("first refused: message {d}, {t}", .{ r.index, r.rejected.reason });
            if (r.rejected.detail.len != 0) try w.print(": {s}", .{r.rejected.detail});
            try w.print("\n  {s}\n", .{r.input});
        }
        if (replay.last) |last| try w.print("last event: {t}\n", .{last});
        if (replay.failed) |f| try w.print("failed: {t}: {s}\n", .{ f.reason, f.cause });
        try w.writeAll("views:");
        if (replay.rt.depth() == 0) try w.writeAll(" none");
        for (0..replay.rt.depth()) |i| try w.print(" {t}", .{replay.rt.frameAt(i).view});
        try w.print("\nrevision: {d}\n", .{replay.rt.revision});
        if (replay.rt.waiting()) |request| try w.print("waits for: {t}\n", .{request.call.op});
    }
};

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2 or std.mem.startsWith(u8, args[1], "-")) {
        std.debug.print(usage, .{});
        return 2;
    }
    const path = args[1];
    const text = std.Io.Dir.cwd().readFileAlloc(init.io, path, init.gpa, .unlimited) catch |err| {
        std.debug.print("gitdesk-replay: can't read {s}: {t}\n", .{ path, err });
        return 1;
    };
    defer init.gpa.free(text);
    var log = Log.read(init.gpa, text) catch |err| {
        std.debug.print("gitdesk-replay: {s} holds no log of GitDesk: {t}\n", .{ path, err });
        return 1;
    };
    defer log.deinit();
    const replay = Replay.run(init.gpa, &log);
    defer replay.destroy();
    var buffer: [4096]u8 = undefined;
    var out = std.Io.File.stdout().writer(init.io, &buffer);
    try replay.report(&out.interface);
    try out.interface.flush();
    return 0;
}
