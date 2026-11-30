//! What the tests of a host share as its shell: the recorder of what the host hands them on its
//! threads, which the test thread reads and waits for, each wait to a deadline; the window in
//! front of what is shown; and the settings a shell passes to `gd_create`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const h = @import("gitdesk_h");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;

/// How long a wait waits at most, in seconds, from when it begins, however often it is woken.
const timeout_seconds = 60;
const timeout: Io.Timeout = .{ .duration = .{ .raw = .fromSeconds(timeout_seconds), .clock = .awake } };

/// A value of the test's own type, `T`, under a lock, with a condition that wakes each wait when
/// it may have changed.
pub fn Recorder(comptime T: type) type {
    return struct {
        const Self = @This();

        io: Io,
        mutex: Io.Mutex = .init,
        changed: Io.Condition = .init,
        /// What was recorded: read and changed between `lock` and `unlock`, and by `wait`'s `look`.
        seen: T,

        /// What was recorded, held until `unlock`.
        pub fn lock(r: *Self) *T {
            r.mutex.lockUncancelable(r.io);
            return &r.seen;
        }

        /// Lets what was recorded go, and wakes each wait.
        pub fn unlock(r: *Self) void {
            r.mutex.unlock(r.io);
            r.changed.broadcast(r.io);
        }

        /// Waits until `look` finds what it looks for in what was recorded, until `timeout` has
        /// passed since the wait began, and returns it. `look(seen, context)` runs under the lock,
        /// returns null where it finds nothing yet, may move a cursor of `T`, and may fail.
        pub fn wait(r: *Self, context: anytype, comptime look: anytype) !Found(@TypeOf(look)) {
            const deadline = timeout.toDeadline(r.io);
            r.mutex.lockUncancelable(r.io);
            defer r.mutex.unlock(r.io);
            while (true) {
                const looked = look(&r.seen, context);
                const found = if (@typeInfo(@TypeOf(looked)) == .error_union) try looked else looked;
                if (found) |value| return value;
                r.changed.waitTimeout(r.io, &r.mutex, deadline) catch |err| switch (err) {
                    error.Timeout => {
                        std.debug.print("waited {d} s for what the host never handed over\n", .{timeout_seconds});
                        return err;
                    },
                    else => return err,
                };
            }
        }
    };
}

/// What a `look` of `Recorder.wait` finds: its return type, without the error and the optional.
fn Found(comptime Look: type) type {
    const Returned = @typeInfo(Look).@"fn".return_type.?;
    const Optional = switch (@typeInfo(Returned)) {
        .error_union => |e| e.payload,
        else => Returned,
    };
    return @typeInfo(Optional).optional.child;
}

/// Records of what was shown, in the order they came, and how far the test has read them. It
/// keeps the first `capacity`; a wait that reads past them fails, and says so.
pub fn Records(comptime Record: type) type {
    return struct {
        const Self = @This();

        pub const capacity = 1024;

        items: std.ArrayList(Record) = .empty,
        /// The records before this one were read by `next`.
        cursor: usize = 0,
        /// How many came past `capacity`, and were not kept.
        dropped: usize = 0,

        pub fn deinit(l: *Self, a: Allocator) void {
            l.items.deinit(a);
        }

        /// Adds `record`, unless `capacity` are kept already.
        pub fn add(l: *Self, a: Allocator, record: Record) void {
            if (l.items.items.len == capacity) {
                l.dropped += 1;
                return;
            }
            l.items.append(a, record) catch @panic("out of memory");
        }

        /// The next record not read yet that `matches(context, record)`, which reads past those
        /// before it; null while none came, and `error.TestRecordsPastCapacityDropped` once those kept are read
        /// and one was dropped.
        pub fn next(l: *Self, context: anytype, comptime matches: anytype) !?Record {
            while (l.cursor < l.items.items.len) {
                l.cursor += 1;
                const record = l.items.items[l.cursor - 1];
                if (matches(context, record)) return record;
            }
            if (l.dropped != 0) return error.TestRecordsPastCapacityDropped;
            return null;
        }

        /// Any record: a `matches` of `next`.
        pub fn any(_: void, _: Record) bool {
            return true;
        }
    };
}

/// The window in front among `windows`, as a person sees it: the one whose `front` is the
/// greatest.
pub fn frontOf(windows: anytype) ?*const @typeInfo(@TypeOf(windows)).pointer.child {
    var front: ?*const @typeInfo(@TypeOf(windows)).pointer.child = null;
    for (windows) |*w| if (front == null or w.front > front.?.front) {
        front = w;
    };
    return front;
}

/// The windows of a `gd_shown`.
pub fn windowsOf(shown: *const h.gd_shown) []const h.gd_window {
    if (shown.windows_len == 0) return &.{};
    return shown.windows[0..shown.windows_len];
}

/// The settings of the sandbox as a shell passes them to `gd_create`, in the sandbox's arena:
/// its folder of the state, the git the harness found, and what git runs with, a home and a
/// config home in the sandbox among it; the time it started at, in UTC; with what the shell `can`
/// do.
pub fn settingsOf(s: *Sandbox, can: []const h.gd_ShellCan) !h.gd_settings {
    const a = s.arena();
    const given = s.git_environment;
    var environment: h.gd_GitEnvironment = std.mem.zeroes(h.gd_GitEnvironment);
    inline for (@typeInfo(@TypeOf(given)).@"struct".field_names) |field| {
        if (@field(given, field)) |value| {
            @field(environment, "has_" ++ field) = 1;
            @field(environment, field) = try a.dupeSentinel(u8, value, 0);
        }
    }
    return .{
        .stateDir = try a.dupeSentinel(u8, s.state_dir, 0),
        .git = try a.dupeSentinel(u8, s.git_program, 0),
        .gitEnvironment = environment,
        .started = sandbox.started,
        .utcOffset = 0,
        .can = can.ptr,
        .can_len = can.len,
    };
}

test "a wait past the records kept fails, once it has read them" {
    const gpa = std.testing.allocator;
    var records: Records(usize) = .{};
    defer records.deinit(gpa);
    for (0..Records(usize).capacity + 2) |i| records.add(gpa, i);
    try std.testing.expectEqual(2, records.dropped);
    for (0..Records(usize).capacity) |i| try std.testing.expectEqual(i, (try records.next({}, Records(usize).any)).?);
    try std.testing.expectError(error.TestRecordsPastCapacityDropped, records.next({}, Records(usize).any));
}
