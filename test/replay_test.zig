//! A session recorded through the C ABI, as a shell records one, against a
//! real repository, and replayed by `gitdesk-replay` on the app core alone:
//! the replay ends where the session did, with no git and no executor, every
//! check of the log holding; it refuses a log of another machine, and says
//! where a log takes another course.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const uim = @import("uim");
const core = @import("gitdesk_core");
const h = @import("gitdesk_h");
const replay_tool = @import("gitdesk_replay");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const gpa = std.testing.allocator;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

comptime {
    _ = core;
}

/// The shell of the test: it keeps the view and the revision of each `shown`
/// with nothing in flight, and counts the refusals.
const Shell = struct {
    io: Io,
    mutex: Io.Mutex = .init,
    changed: Io.Condition = .init,
    seen: [64]Seen = undefined,
    count: usize = 0,
    cursor: usize = 0,
    rejected: usize = 0,

    const Seen = struct { view: u32, revision: u64 };
    const timeout: Io.Timeout = .{ .duration = .{ .raw = .fromSeconds(60), .clock = .awake } };

    fn onEvent(ctx: ?*anyopaque, event: [*c]const h.gd_event) callconv(.c) void {
        const shell: *Shell = @ptrCast(@alignCast(ctx.?));
        defer h.gd_release_event(event);
        shell.mutex.lockUncancelable(shell.io);
        defer {
            shell.mutex.unlock(shell.io);
            shell.changed.broadcast(shell.io);
        }
        switch (event.*.type) {
            h.GD_EVENT_SHOWN => {
                const shown: *const h.gd_shown = event.*.shown;
                if (shown.running_len != 0) return;
                shell.seen[shell.count] = .{ .view = h.gd_top(event).*.view_id, .revision = shown.revision };
                shell.count += 1;
            },
            h.GD_EVENT_REJECTED => shell.rejected += 1,
            else => {},
        }
    }

    /// The next view shown with nothing in flight.
    fn next(shell: *Shell) !Seen {
        shell.mutex.lockUncancelable(shell.io);
        defer shell.mutex.unlock(shell.io);
        while (shell.cursor == shell.count) try shell.changed.waitTimeout(shell.io, &shell.mutex, timeout);
        shell.cursor += 1;
        return shell.seen[shell.cursor - 1];
    }

    /// Once the run of `Clock.Minute` posted the time it posts at once as a working tree opens,
    /// and its event came: the last view shown with nothing in flight, past which `next` reads on
    /// (docs/adr/0158-a-source-posts-the-time-and-a-message-carries-none.md).
    fn afterMinute(shell: *Shell, gd: anytype, recording: *sandbox.Recording) !Seen {
        try sandbox.awaitMinute(h, gd, recording, shell.io);
        shell.mutex.lockUncancelable(shell.io);
        defer shell.mutex.unlock(shell.io);
        shell.cursor = shell.count;
        return shell.seen[shell.cursor - 1];
    }

    /// Waits until the core refused `n` messages.
    fn refusals(shell: *Shell, n: usize) !void {
        shell.mutex.lockUncancelable(shell.io);
        defer shell.mutex.unlock(shell.io);
        while (shell.rejected < n) try shell.changed.waitTimeout(shell.io, &shell.mutex, timeout);
    }
};

/// What the recording shell can do: two of the cases, so a replay that made its app core without
/// them would offer other actions, and its checks would differ.
const can = [_]h.gd_ShellCan{ h.GD_ShellCan_installCLI, h.GD_ShellCan_chooseProgram };

/// The settings of the sandbox as a shell passes them to `gd_create`, with what it can do.
fn settingsOf(s: *Sandbox) !h.gd_settings {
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
        .can = &can,
        .can_len = can.len,
    };
}

/// The log of a session a shell recorded against a real repository: the onboarding, a
/// repository, a message for a view that is gone, and a diff; and the revision it ended at.
const Recorded = struct {
    text: []u8,
    revision: u64,
};

fn record(s: *Sandbox) !Recorded {
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n", "Add a");
    try s.write("work/a.txt", "1\ntwo\n3\n");

    var shell: Shell = .{ .io = s.io };
    var recording: sandbox.Recording = .{ .gpa = gpa, .io = s.io };
    defer recording.deinit();
    const settings = try settingsOf(s);
    const gd = h.gd_create(&settings) orelse return error.NoCore;
    defer h.gd_destroy(gd);
    h.gd_record(gd, sandbox.Recording.onLine, &recording);
    h.gd_start(gd, Shell.onEvent, null, null, &shell);

    var seen = try shell.next();
    try expectEqual(@as(u32, h.GD_VIEW_WelcomeConfigureGit), seen.view);
    h.gd_edit_WelcomeConfigureGit_name(gd, seen.revision, "Ada Lovelace");
    seen = try shell.next();
    h.gd_edit_WelcomeConfigureGit_email(gd, seen.revision, "ada@example.com");
    seen = try shell.next();
    h.gd_send_dialog_submit(gd, seen.revision);
    const welcome = seen.revision;
    seen = try shell.next();
    try expectEqual(@as(u32, h.GD_VIEW_NoRepositoriesView), seen.view);
    h.gd_send_repository_addLocal_open(gd, seen.revision);
    seen = try shell.next();
    h.gd_edit_AddLocalRepositoryDialog_path(gd, seen.revision, try s.arena().dupeSentinel(u8, repo, 0));
    seen = try shell.next();
    h.gd_send_dialog_submit(gd, seen.revision);
    seen = try shell.next();
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);
    seen = try shell.afterMinute(gd, &recording);
    h.gd_send_dialog_submit(gd, welcome); // stale: refused
    try shell.refusals(1);
    const file: h.gd_Path = .{ .path = "a.txt" };
    h.gd_send_changes_file_select(gd, seen.revision, &file);
    seen = try shell.next();
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);
    // Each line came before the event of its message.
    return .{ .text = try recording.copy(), .revision = seen.revision };
}

test "a session a shell recorded replays on the app core to the view it ended on" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const recorded = try record(s);
    defer gpa.free(recorded.text);
    const text = recorded.text;

    var reader = try replay_tool.Log.Reader.init(gpa, text);
    defer reader.deinit();
    // The settings of the session read back from the first line, as the shell created the core with them.
    const settings = reader.settings.?;
    try expectEqualStrings(s.state_dir, settings.stateDir);
    try expectEqualStrings(s.git_program, settings.git);
    try expect(uim.typed.eql(s.git_environment, settings.gitEnvironment));
    const ShellCan = @import("gitdesk_machine").types.ShellCan;
    try std.testing.expectEqualSlices(ShellCan, &.{ .installCLI, .chooseProgram }, settings.can);
    const replay = try replay_tool.Replay.run(gpa, &reader);
    defer replay.destroy();
    // The app core of the replay can do what the recording shell could, and offers what it offered.
    try expect(replay.app.can.contains(.chooseProgram) and !replay.app.can.contains(.notify));

    // Every message replayed, every check holding, the stale one refused again, and nothing broke.
    try expectEqual(std.mem.count(u8, text, "\n") - 1, replay.messages);
    try expectEqual(null, replay.differed);
    try expectEqualStrings("", replay.cut_off);
    try expectEqual(1, replay.refused);
    try expectEqual(.stale, replay.first_refused.?.rejected.reason);
    try expectEqual(null, replay.failed);
    try expectEqual(.shown, replay.last.?);

    // The same view at the same revision, with the diff of the file the session selected.
    try expectEqual(recorded.revision, replay.rt.revision);
    try expectEqual(1, replay.rt.depth());
    try expectEqual(.ChangesView, replay.rt.top().?.view);
    try expectEqual(null, replay.rt.waiting());
    const shown = replay.rt.refresh().shown;
    const diff = switch (shown.top().view_model.ChangesView.diff) {
        .lines => |lines| lines,
        else => return error.TestExpectedLines,
    };
    try expectEqualStrings("a.txt", diff.path);

    // What the tool prints.
    var out: Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try replay.report(&out.writer);
    try expect(std.mem.find(u8, out.written(), "recorded with: state ") != null);
    try expect(std.mem.find(u8, out.written(), "\nthe shell could: installCLI chooseProgram\n") != null);
    try expect(std.mem.find(u8, out.written(), "1 refused\n") != null);
    try expect(std.mem.find(u8, out.written(), "differs") == null);
    try expect(std.mem.find(u8, out.written(), "\nviews: ChangesView\n") != null);
}

test "a log cut off, of another machine, or whose replay takes another course, says so" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const recorded = try record(s);
    defer gpa.free(recorded.text);
    const text = recorded.text;
    const messages = std.mem.count(u8, text, "\n") - 1;

    // Cut off in its last line, as a crash leaves a log: the messages before it replay.
    {
        var reader = try replay_tool.Log.Reader.init(gpa, text[0 .. text.len - 10]);
        defer reader.deinit();
        const replay = try replay_tool.Replay.run(gpa, &reader);
        defer replay.destroy();
        try expectEqual(messages - 1, replay.messages);
        try expectEqual(null, replay.differed);
        var out: Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try replay.report(&out.writer);
        try expect(std.mem.find(u8, out.written(), "cut off") != null);
    }

    // A third message that is none of the machine: the two before it replay, and the report
    // says where it stopped.
    {
        var at: usize = 0;
        for (0..3) |_| at = std.mem.findScalarPos(u8, text, at, '\n').? + 1;
        const broken = try std.mem.concat(gpa, u8, &.{ text[0..at], "{\"message\":{\"nothing\":1}}\n", text[at..] });
        defer gpa.free(broken);
        var reader = try replay_tool.Log.Reader.init(gpa, broken);
        defer reader.deinit();
        const replay = try replay_tool.Replay.run(gpa, &reader);
        defer replay.destroy();
        try expectEqual(2, replay.messages);
        try expectEqual(2, replay.unread.?.index);
        var out: Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try replay.report(&out.writer);
        try expect(std.mem.find(u8, out.written(), "replayed 2 messages") != null);
        try expect(std.mem.find(u8, out.written(), "unread: message 2 is no message of GitDesk") != null);
        try expect(std.mem.find(u8, out.written(), "cut off") == null);
    }

    // Recorded on another machine: refused before any message, with both digests.
    {
        const other = try gpa.dupe(u8, text);
        defer gpa.free(other);
        const digest = "{\"machine\":\"".len;
        other[digest] = if (other[digest] == '0') '1' else '0';
        var reader = try replay_tool.Log.Reader.init(gpa, other);
        defer reader.deinit();
        try std.testing.expectError(error.OtherMachine, replay_tool.Replay.run(gpa, &reader));
        var out: Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try replay_tool.reportOtherMachine(&out.writer, "other.log", &reader);
        const mine = try std.fmt.allocPrint(gpa, "this machine's {x:0>16}\n", .{replay_tool.M.digest});
        defer gpa.free(mine);
        try expect(std.mem.find(u8, out.written(), other[digest .. digest + 16]) != null);
        try expect(std.mem.find(u8, out.written(), mine) != null);
    }

    // The effects of the third message other than the log says: the replay stops there.
    {
        const changed = try gpa.dupe(u8, text);
        defer gpa.free(changed);
        var at: usize = 0;
        for (0..3) |_| at = std.mem.findScalarPos(u8, changed, at, '\n').? + 1;
        const hash = std.mem.findPos(u8, changed, at, "\"effects\":\"").? + "\"effects\":\"".len;
        changed[hash] = if (changed[hash] == '0') '1' else '0';
        var reader = try replay_tool.Log.Reader.init(gpa, changed);
        defer reader.deinit();
        const replay = try replay_tool.Replay.run(gpa, &reader);
        defer replay.destroy();
        try expectEqual(3, replay.messages);
        try expectEqual(2, replay.differed.?.index);
        try expectEqual(.effects, replay.differed.?.part);
        var out: Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try replay.report(&out.writer);
        try expect(std.mem.find(u8, out.written(), "differs: message 2, in the effects it asked for") != null);
    }
}

test "a change from outside a session recorded replays without its watcher" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");

    var shell: Shell = .{ .io = s.io };
    var recording: sandbox.Recording = .{ .gpa = gpa, .io = s.io };
    defer recording.deinit();
    const settings = try settingsOf(s);
    const gd = h.gd_create(&settings) orelse return error.NoCore;
    defer h.gd_destroy(gd);
    h.gd_record(gd, sandbox.Recording.onLine, &recording);
    h.gd_start(gd, Shell.onEvent, null, null, &shell);

    var seen = try shell.next();
    h.gd_edit_WelcomeConfigureGit_name(gd, seen.revision, "Ada Lovelace");
    seen = try shell.next();
    h.gd_edit_WelcomeConfigureGit_email(gd, seen.revision, "ada@example.com");
    seen = try shell.next();
    h.gd_send_dialog_submit(gd, seen.revision);
    seen = try shell.next();
    h.gd_send_repository_addLocal_open(gd, seen.revision);
    seen = try shell.next();
    h.gd_edit_AddLocalRepositoryDialog_path(gd, seen.revision, try s.arena().dupeSentinel(u8, repo, 0));
    seen = try shell.next();
    h.gd_send_dialog_submit(gd, seen.revision);
    seen = try shell.next();
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);
    seen = try shell.afterMinute(gd, &recording);

    // A file written in an editor: the run of `Folder.Watch` starts `ReadChanges`, which the
    // session records. The file is written again until it does, the watch being on by then.
    var written: usize = 0;
    while (!recording.holds("ReadChanges")) : (written += 1) {
        if (written == 40) return error.TestNothingRecorded;
        try s.write("work/b.txt", "b\n");
        try s.io.sleep(.fromMilliseconds(250), .awake);
    }
    // The read ends with nothing in flight.
    seen = try shell.next();
    const text = try recording.copy();
    defer gpa.free(text);

    var reader = try replay_tool.Log.Reader.init(gpa, text);
    defer reader.deinit();
    const replay = try replay_tool.Replay.run(gpa, &reader);
    defer replay.destroy();
    try expectEqual(std.mem.count(u8, text, "\n") - 1, replay.messages);
    try expectEqual(null, replay.differed);
    try expectEqual(null, replay.failed);
    // What is refused again is what the session refused: a start of the read while one runs.
    if (replay.first_refused) |refused| {
        try expectEqual(.post_task, std.meta.activeTag(refused.rejected.message));
        try expectEqual(.already_running, refused.rejected.reason);
    }
    // The replay read what the session read: the file written outside is a change.
    const files = replay.rt.refresh().shown.top().view_model.ChangesView.files orelse return error.TestExpectedFiles;
    const listed = for (files) |file| {
        if (std.mem.eql(u8, file.path, "b.txt")) break true;
    } else false;
    try expect(listed);
}

test "the text of no log is refused" {
    try std.testing.expectError(error.UnknownField, replay_tool.Log.Reader.init(gpa, "{\"messages\":[]}\n"));
    try std.testing.expectError(error.NoFirstLine, replay_tool.Log.Reader.init(gpa, ""));
}
