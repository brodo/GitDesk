//! gitdesk-drive: a command of a driven session of GitDesk, which `zig build drive` starts in the
//! session of the second user: the app on one sample repository, which takes what a person does
//! with a mouse and a keyboard, one command at a time, and answers each with a picture of the
//! screen (docs/architecture-testing.md, "Shell: a driven session"). It prints the path of that
//! picture, a PNG this user reads.
//!
//! `<dir>` is the folder the session was started with, where the pictures land, in order, beside
//! the log of the commands, `commands.log`, with the time each was given and the seconds it took.
//! The session's folder in the second user's session, which the app reads the commands from, is
//! named in `<dir>/session` (Drive.swift).

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const usage =
    \\usage: gitdesk-drive <dir> <command>
    \\
    \\Each command acts as a person's mouse or keyboard, lets the app settle, and prints the path of
    \\a picture of the screen after it: a PNG of the top left of the screen, the app's windows with
    \\what is over them (a menu, a sheet, a popover, another window), and the menu bar across its
    \\top. A point X Y is a pixel of that picture, from its top left corner, X across and Y down;
    \\a pixel is a point of the screen, so the picture is at a scale of 1. A click on a title of the
    \\menu bar opens its menu, and a click on an item of an open menu picks it.
    \\
    \\  shot                     the picture, with nothing done
    \\  click X Y                a click of the left button at X Y
    \\  right-click X Y          a click of the right button, which opens a context menu
    \\  double-click X Y         two clicks at X Y
    \\  drag X1 Y1 X2 Y2         the left button pressed at X1 Y1, moved to X2 Y2 and let go there
    \\  scroll X Y DY            a scroll of the wheel over X Y, DY points down, or up where negative
    \\  type TEXT                the text typed, as on the keyboard, into what has the focus
    \\  key COMBO                a key with its modifiers: cmd+shift+n, alt+left, return, escape, tab,
    \\                           delete, forwarddelete, space, up, down, left, right, home, end,
    \\                           pageup, pagedown, a letter, a digit or a sign of a US keyboard
    \\  end                      ends the app; the check of the sample's tasks then runs, and the
    \\                           session's folder holds its pictures, log and check
    \\
    \\The session ends by itself where no command came for 10 minutes.
    \\
;

/// How long a command waits for the session to take commands, for its answer, and `end` for the
/// session to end, in seconds.
const wait_ready = 600;
const wait_answer = 120;
const wait_end = 300;

const Verb = struct { name: []const u8, numbers: ?usize };

/// The commands, with the count of the numbers each takes, or null for a text.
const verbs = [_]Verb{
    .{ .name = "shot", .numbers = 0 },
    .{ .name = "click", .numbers = 2 },
    .{ .name = "right-click", .numbers = 2 },
    .{ .name = "double-click", .numbers = 2 },
    .{ .name = "drag", .numbers = 4 },
    .{ .name = "scroll", .numbers = 3 },
    .{ .name = "type", .numbers = null },
    .{ .name = "key", .numbers = null },
    .{ .name = "end", .numbers = 0 },
};

fn fail(comptime format: []const u8, args: anytype) u8 {
    std.debug.print("gitdesk-drive: " ++ format ++ "\n", args);
    return 1;
}

fn exists(io: Io, dir: Io.Dir, sub: []const u8) bool {
    dir.access(io, sub, .{}) catch return false;
    return true;
}

fn pause(io: Io) void {
    io.sleep(Io.Duration.fromMilliseconds(50), .awake) catch {};
}

/// The time now, as `2026-12-12T09:30:05Z`.
fn timeNow(arena: Allocator, io: Io) ![]const u8 {
    const seconds: u64 = @intCast(Io.Clock.real.now(io).toSeconds());
    const epoch: std.time.epoch.EpochSeconds = .{ .secs = seconds };
    const year_day = epoch.getEpochDay().calculateYearDay();
    const month_day = year_day.calculateMonthDay();
    const day = epoch.getDaySeconds();
    return std.fmt.allocPrint(arena, "{d}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}Z", .{
        year_day.year,
        month_day.month.numeric(),
        month_day.day_index + 1,
        day.getHoursIntoDay(),
        day.getMinutesIntoHour(),
        day.getSecondsIntoMinute(),
    });
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 3) {
        std.debug.print(usage, .{});
        return 64;
    }
    const verb = for (verbs) |v| {
        if (std.mem.eql(u8, v.name, args[2])) break v;
    } else {
        std.debug.print("gitdesk-drive: no command {s}\n" ++ usage, .{args[2]});
        return 64;
    };
    const words = args[3..];
    if (verb.numbers) |count| {
        var numbers = words.len == count;
        for (words) |word| _ = std.fmt.parseInt(i32, word, 10) catch {
            numbers = false;
        };
        if (!numbers) {
            std.debug.print("gitdesk-drive: {s} takes {d} whole numbers\n" ++ usage, .{ verb.name, count });
            return 64;
        }
    } else if (words.len == 0) {
        std.debug.print("gitdesk-drive: {s} takes what to type or press\n" ++ usage, .{verb.name});
        return 64;
    }
    const line = try std.mem.join(arena, " ", args[2..]);

    // The session takes commands once its folder names it, which `zig build drive` writes once the
    // app is built and the smoke slot is its, and the app is up on its repository.
    const cwd = Io.Dir.cwd();
    var waited: usize = 0;
    var dir, const session_path = while (true) : (waited += 1) {
        if (cwd.openDir(io, args[1], .{})) |opened| {
            if (exists(io, opened, "ended")) return fail("the session of {s} has ended", .{args[1]});
            if (opened.readFileAlloc(io, "session", arena, .limited(4096))) |text| {
                break .{ opened, std.mem.trimEnd(u8, text, "\n") };
            } else |_| {}
            var closing = opened;
            closing.close(io);
        } else |_| {}
        if (waited > wait_ready * 20) {
            return fail("{s} names no session after {d} s: start one with zig build drive -- <sample> {s}", .{
                args[1], wait_ready, args[1],
            });
        }
        pause(io);
    };
    defer dir.close(io);
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const root = try arena.dupe(u8, buffer[0..try dir.realPath(io, &buffer)]);
    var session = while (true) : (waited += 1) {
        if (cwd.openDir(io, session_path, .{})) |opened| {
            if (exists(io, opened, "ready")) break opened;
            opened.close(io);
        } else |_| {}
        if (exists(io, dir, "ended")) return fail("the session of {s} has ended", .{root});
        if (waited > wait_ready * 20) return fail("the session of {s} took no command in {d} s", .{ root, wait_ready });
        pause(io);
    };
    defer session.close(io);

    // The command's number: one more than those in the log.
    const log = dir.readFileAlloc(io, "commands.log", arena, .unlimited) catch |err| switch (err) {
        error.FileNotFound => "",
        else => return err,
    };
    const number = std.mem.count(u8, log, "\n") + 1;
    const name = try std.fmt.allocPrint(arena, "commands/{d}", .{number});
    const part = try std.fmt.allocPrint(arena, "commands/.{d}", .{number});
    try session.writeFile(io, .{ .sub_path = part, .data = try std.mem.concat(arena, u8, &.{ line, "\n" }) });
    try session.rename(part, session, name, io);
    const given = try timeNow(arena, io);
    const started = Io.Clock.awake.now(io);

    const answer_name = try std.fmt.allocPrint(arena, "answers/{d}", .{number});
    waited = 0;
    const answer = while (true) : (waited += 1) {
        if (session.readFileAlloc(io, answer_name, arena, .limited(64 * 1024))) |text| break text else |_| {}
        if (exists(io, dir, "ended")) return fail("the session of {s} ended without an answer", .{root});
        if (waited > wait_answer * 20) return fail("the app gave no answer in {d} s", .{wait_answer});
        pause(io);
    };
    session.deleteFile(io, answer_name) catch {};
    const took = started.untilNow(io, .awake).toMilliseconds();
    const said = std.mem.trimEnd(u8, answer, "\n");

    var result: []const u8 = undefined;
    if (std.mem.startsWith(u8, said, "ok ")) {
        const picture = try std.fmt.allocPrint(arena, "{d:0>4}-{s}.png", .{ number, verb.name });
        try Io.Dir.copyFile(cwd, said[3..], dir, picture, io, .{});
        result = try std.fs.path.join(arena, &.{ root, picture });
    } else {
        result = said;
    }
    const entry = try std.fmt.allocPrint(arena, "{s}{s}\t{d}.{d:0>3}\t{s}\t{s}\n", .{
        log,
        given,
        @divTrunc(took, 1000),
        @as(u64, @intCast(@mod(took, 1000))),
        line,
        result,
    });
    try dir.writeFile(io, .{ .sub_path = "commands.log", .data = entry });
    if (!std.mem.startsWith(u8, said, "ok ")) {
        std.debug.print("gitdesk-drive: {s}\n", .{said});
        return 1;
    }

    var stdout_buffer: [4096]u8 = undefined;
    var stdout = Io.File.stdout().writer(io, &stdout_buffer);
    const out = &stdout.interface;
    try out.print("{s}\n", .{result});
    try out.flush();
    if (std.mem.eql(u8, verb.name, "end")) {
        waited = 0;
        while (!exists(io, dir, "ended")) : (waited += 1) {
            if (waited > wait_end * 20) return fail("the session did not end in {d} s", .{wait_end});
            pause(io);
        }
        try out.print("the session ended: its pictures, log and check are in {s}\n", .{root});
        try out.flush();
    }
    return 0;
}
