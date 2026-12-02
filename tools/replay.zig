//! gitdesk-replay: replays the log of a session a shell recorded, and says
//! where it ended.
//!
//!     zig build replay -- <log file>
//!
//! The log is the lines `gd_record` hands a shell (ADR 0160): the first names
//! the machine and the build and holds the settings of the session, and each one after is a
//! message the runtime received, the outcome of each effect among them, with
//! a check of what it led to. The replay hands the messages to a fresh
//! runtime on a fresh app core, once through, with the library's
//! `MessageLog(M).Reader.replaying`, which says how each message ended and
//! stops at the first whose check differs, and runs no effect, so it needs
//! no git, no repository and no folder of the app's state
//! ([ADR 0080](../docs/adr/index.md#0080)).
//! The app core is made from the log's settings: GitDesk's takes none of
//! them, since they name only what the executors use, and the report says
//! what they were.
//!
//! A log of another build of the same machine replays as one of the same
//! build does: the first line names the build it was recorded on, the commit
//! with `+changes` where git listed a change
//! ([ADR 0281](../docs/adr/0281-a-log-names-the-build-it-was-recorded-on.md)),
//! and the report says whether a message whose check differs was led
//! otherwise by a change between the two builds or by a fault.
//!
//! It prints the settings, the build the log was recorded on beside the one
//! that replays it, how many messages it replayed and how many the runtime
//! refused, the first refused one with its reason, the message whose check
//! differed and in what, with what the builds say of it, a line that was cut
//! off, the event the last
//! message led to, and each window open, with its views, its revision and the
//! call it waits for. It exits with 1 if the file can't be read, holds no log, or holds a
//! log of another machine, whose digest it prints beside this machine's.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
const gitdesk_build = @import("gitdesk_build");
const App = gitdesk_app.App;
pub const M = gitdesk_app.M;
const Rt = gitdesk_app.Rt;
const must = uim.must;

pub const Log = uim.MessageLog(M);

const usage = "usage: zig build replay -- <log file>\n";

/// A log replayed on a fresh app core, and what its messages led to.
pub const Replay = struct {
    gpa: Allocator,
    /// Holds the copies of what the runtime's events said, and of the settings.
    arena: std.heap.ArenaAllocator,
    app: *App,
    rt: *Rt,
    /// The settings of the session.
    settings: M.Settings,
    /// The build the session was recorded on, as the log names it; null for one that names none.
    recorded_on: ?[]const u8 = null,
    /// The build that replays it: this one's.
    replayed_on: ?[]const u8 = gitdesk_build.build,
    /// How many messages were replayed.
    messages: usize = 0,
    /// How many of them the runtime refused.
    refused: usize = 0,
    /// The first message the runtime refused.
    first_refused: ?Refusal = null,
    /// The message whose check differed, after which the replay stopped.
    differed: ?Difference = null,
    /// The line that holds no message of the machine, where the replay stopped; the messages
    /// before it are replayed.
    unread: ?Unread = null,
    /// The line the log was cut off in, empty for a whole log.
    cut_off: []const u8 = "",
    /// The event the last message led to; null for a log without messages.
    last: ?std.meta.Tag(Log.Event) = null,
    /// Why the machine broke, if it did.
    failed: ?Log.Failed = null,

    pub const Refusal = struct {
        /// Its place in the log, from 0.
        index: usize,
        /// The line of the message.
        line: []const u8,
        rejected: Log.Rejected,
    };

    pub const Unread = struct {
        /// Its place in the log, from 0.
        index: usize,
        why: uim.message_log.ReadError,
    };

    pub const Difference = struct {
        index: usize,
        part: uim.message_log.Part,
        line: []const u8,
    };

    /// The app core of the session: made from its settings, as the core's
    /// project makes it, so it can do what the recording shell could.
    fn appOf(gpa: Allocator, settings: M.Settings) *App {
        return App.create(gpa, .of(settings));
    }

    /// Replays the log `reader` reads once through, on a fresh runtime on a
    /// fresh app core made from the log's settings, as a shell's core makes
    /// them, and keeps what a report says of each message. A log of another
    /// machine is refused before any message.
    pub fn run(gpa: Allocator, reader: *Log.Reader) (uim.message_log.ReadError || error{OtherMachine})!*Replay {
        const settings = reader.settings orelse return error.OtherMachine;
        const replay = must(gpa.create(Replay));
        replay.* = .{
            .gpa = gpa,
            .arena = .init(gpa),
            .app = undefined,
            .rt = undefined,
            .settings = undefined,
        };
        const a = replay.arena.allocator();
        replay.settings = uim.typed.clone(a, settings);
        if (reader.build) |build| replay.recorded_on = must(a.dupe(u8, build));
        replay.app = appOf(gpa, replay.settings);
        replay.rt = Rt.create(gpa, .of(replay.app));
        errdefer replay.destroy();
        var messages = try reader.replaying(replay.rt);
        while (true) {
            const next = messages.next() catch |err| {
                replay.unread = .{ .index = replay.messages, .why = err };
                break;
            };
            const message = next orelse break;
            replay.messages += 1;
            replay.last = std.meta.activeTag(message.event);
            switch (message.event) {
                .rejected => |rejected| {
                    replay.refused += 1;
                    if (replay.first_refused == null) replay.first_refused = .{
                        .index = message.index,
                        .line = must(a.dupe(u8, message.text)),
                        .rejected = uim.typed.clone(a, rejected),
                    };
                },
                .failed => |failed| replay.failed = uim.typed.clone(a, failed),
                else => {},
            }
            if (message.differs) |part| replay.differed = .{
                .index = message.index,
                .part = part,
                .line = must(a.dupe(u8, message.text)),
            };
        }
        if (replay.differed == null and replay.unread == null) replay.cut_off = must(a.dupe(u8, reader.cutOff()));
        return replay;
    }

    pub fn destroy(replay: *Replay) void {
        replay.rt.destroy();
        replay.app.destroy();
        replay.arena.deinit();
        replay.gpa.destroy(replay);
    }

    /// How the build the session was recorded on stands to the one that replays it.
    pub const Builds = enum {
        /// The same commit, without changes: a message that differs is a fault.
        same,
        /// The same commit, each with uncommitted changes, which may differ.
        same_commit,
        /// Another build, or one that names none replays: a change between the two may lead a
        /// message otherwise.
        other,
        /// The log names none.
        unnamed,
    };

    pub fn builds(replay: *const Replay) Builds {
        const recorded = replay.recorded_on orelse return .unnamed;
        const replayed = replay.replayed_on orelse return .other;
        if (!std.mem.eql(u8, recorded, replayed)) return .other;
        return if (std.mem.endsWith(u8, recorded, changes)) .same_commit else .same;
    }

    /// What the build of a commit with uncommitted changes ends in (`tools/build_name.zig`).
    const changes = "+changes";

    /// The build that replays, as a report names it.
    fn replayedOn(replay: *const Replay) []const u8 {
        return replay.replayed_on orelse "one that names none";
    }

    /// The open views of the window `id`, the bottom one first, in `a`.
    pub fn views(replay: *const Replay, a: Allocator, id: u64) []const M.View {
        const out = must(a.alloc(M.View, replay.rt.depth(id)));
        for (out, 0..) |*view, i| view.* = replay.rt.frameAt(id, i).view;
        return out;
    }

    /// Writes where the replay ended.
    pub fn report(replay: *Replay, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("recorded with: state {s}, git {s}\n", .{ replay.settings.stateDir, replay.settings.git });
        switch (replay.builds()) {
            .same => try w.print("build: {s}, the one that replays it\n", .{replay.recorded_on.?}),
            .same_commit => try w.print("build: {s}, as the one that replays it; the uncommitted changes of " ++
                "the two may differ\n", .{replay.recorded_on.?}),
            .other => try w.print("build: recorded on {s}, replayed on {s}: the builds differ\n", .{
                replay.recorded_on.?, replay.replayedOn(),
            }),
            .unnamed => try w.print("build: the log names none; replayed on {s}\n", .{replay.replayedOn()}),
        }
        try w.writeAll("the shell could:");
        if (replay.settings.can.len == 0) try w.writeAll(" none of what a shell may lack");
        for (replay.settings.can) |case| try w.print(" {t}", .{case});
        try w.writeAll("\n");
        try w.print("replayed {d} messages, {d} refused\n", .{ replay.messages, replay.refused });
        if (replay.first_refused) |r| {
            try w.print("first refused: message {d}, {t}", .{ r.index, r.rejected.reason });
            if (r.rejected.detail.len != 0) try w.print(": {s}", .{r.rejected.detail});
            try w.print("\n  {s}\n", .{r.line});
        }
        if (replay.differed) |d| {
            const what = switch (d.part) {
                .event => "the event it led to",
                .effects => "the effects it asked for",
                .sources => "the runs of sources it turned on and off",
            };
            try w.print("differs: message {d}, in {s}; the replay stopped there\n  {s}\n", .{ d.index, what, d.line });
            switch (replay.builds()) {
                .same => try w.print("  recorded and replayed on build {s}: the app decided by something the " ++
                    "log does not hold, which is a fault\n", .{replay.recorded_on.?}),
                .same_commit => try w.print("  recorded and replayed on build {s}, whose uncommitted changes " ++
                    "may differ: a change between them, or a fault\n", .{replay.recorded_on.?}),
                .other => try w.print("  recorded on build {s}, replayed on {s}: a change between them may lead " ++
                    "this message otherwise; replay it on {s}\n", .{
                    replay.recorded_on.?, replay.replayedOn(), replay.recorded_on.?,
                }),
                .unnamed => try w.writeAll("  the log names no build it was recorded on: a change of the code " ++
                    "since, or a fault\n"),
            }
        }
        if (replay.unread) |u| {
            try w.print("unread: message {d} is no message of GitDesk ({t}); the replay stopped there\n", .{
                u.index, u.why,
            });
        }
        if (replay.cut_off.len != 0) try w.print("cut off: a line after the last message\n", .{});
        if (replay.last) |last| try w.print("last event: {t}\n", .{last});
        if (replay.failed) |f| try w.print("failed: {t}: {s}\n", .{ f.reason, f.cause });
        // Every window open, in the order it opened: its views, its revision and what it waits for.
        const open = replay.rt.windows(replay.arena.allocator());
        if (open.len == 0) try w.writeAll("windows: none\n");
        for (open) |ref| {
            const id = ref.id;
            try w.print("window {d}, {t}:\n  views:", .{ id, std.meta.activeTag(ref.window) });
            if (replay.rt.depth(id) == 0) try w.writeAll(" none");
            for (0..replay.rt.depth(id)) |i| try w.print(" {t}", .{replay.rt.frameAt(id, i).view});
            try w.print("\n  revision: {d}\n", .{replay.rt.revisionOf(id) orelse 0});
            if (replay.rt.waiting(id)) |request| try w.print("  waits for: {t}\n", .{request.call.op});
        }
    }
};

/// Writes why a log of another machine is not replayed.
pub fn reportOtherMachine(w: *std.Io.Writer, path: []const u8, reader: *const Log.Reader) std.Io.Writer.Error!void {
    try w.print("gitdesk-replay: {s} was recorded on another machine: " ++
        "the log's digest is {x:0>16}, this machine's {x:0>16}\n", .{ path, reader.machine, M.digest });
}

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
    var reader = Log.Reader.init(init.gpa, text) catch |err| {
        std.debug.print("gitdesk-replay: {s} holds no log of GitDesk: {t}\n", .{ path, err });
        return 1;
    };
    defer reader.deinit();
    var buffer: [4096]u8 = undefined;
    var out = std.Io.File.stdout().writer(init.io, &buffer);
    const replay = Replay.run(init.gpa, &reader) catch |err| switch (err) {
        error.OtherMachine => {
            var errors = std.Io.File.stderr().writer(init.io, &.{});
            try reportOtherMachine(&errors.interface, path, &reader);
            return 1;
        },
        else => {
            std.debug.print("gitdesk-replay: a line of {s} holds no message of GitDesk: {t}\n", .{ path, err });
            return 1;
        },
    };
    defer replay.destroy();
    try replay.report(&out.interface);
    try out.interface.flush();
    return if (replay.unread == null) 0 else 1;
}
