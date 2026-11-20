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

/// The shell of the test: it keeps the view and the revision of each `shown` with nothing in
/// flight, with the message it answers, and passes over one that answers a runner's message, such
/// as the time the run of `Clock.Minute` posts, whenever it comes. It keeps what every event
/// answers, and the first task a runner started
/// (docs/adr/index.md#0199).
const Shell = struct {
    io: Io,
    mutex: Io.Mutex = .init,
    changed: Io.Condition = .init,
    seen: [64]Seen = undefined,
    count: usize = 0,
    cursor: usize = 0,
    /// The type of each event, by the number of the message it answers.
    answered: std.AutoHashMapUnmanaged(u64, c_uint) = .empty,
    /// The number of the first message of a runner that started a task, once its event came.
    runner_task: ?u64 = null,

    /// The view of the one window, by its id, which a message to it names.
    const Seen = struct { answers: u64, window: u64, view: u32, revision: u64 };
    const timeout: Io.Timeout = .{ .duration = .{ .raw = .fromSeconds(60), .clock = .awake } };

    fn deinit(shell: *Shell) void {
        shell.answered.deinit(gpa);
    }

    fn onEvent(ctx: ?*anyopaque, event: [*c]const h.gd_event) callconv(.c) void {
        const shell: *Shell = @ptrCast(@alignCast(ctx.?));
        defer h.gd_release_event(event);
        shell.mutex.lockUncancelable(shell.io);
        defer {
            shell.mutex.unlock(shell.io);
            shell.changed.broadcast(shell.io);
        }
        const answers = event.*.answers;
        shell.answered.put(gpa, answers.number, event.*.type) catch @panic("out of memory");
        if (answers.sender == h.GD_SENDER_RUNNER) {
            if (answers.message == h.GD_MESSAGE_POST_TASK and shell.runner_task == null)
                shell.runner_task = answers.number;
            return;
        }
        if (event.*.type != h.GD_EVENT_SHOWN or event.*.shown.*.running_len != 0) return;
        // The window in front, as a person sees it: the start's first, which takes the repository
        // added for its own.
        var front: ?*const h.gd_window = null;
        const shown = event.*.shown;
        if (shown.*.windows_len == 0) return;
        const windows: [*]const h.gd_window = @ptrCast(shown.*.windows);
        for (0..shown.*.windows_len) |i| {
            const w = &windows[i];
            if (front == null or w.front > front.?.front) front = w;
        }
        const window = front orelse return;
        if (window.stack_len == 0) return;
        shell.seen[shell.count] = .{
            .answers = answers.number,
            .window = window.id,
            .view = h.gd_top(window).*.view_id,
            .revision = window.revision,
        };
        shell.count += 1;
    }

    /// The view shown with nothing in flight once the message `number` was handled: the first
    /// that answers it or a later message, an executor's that ends what it began among them.
    fn after(shell: *Shell, number: u64) !Seen {
        shell.mutex.lockUncancelable(shell.io);
        defer shell.mutex.unlock(shell.io);
        while (true) {
            while (shell.cursor < shell.count) {
                shell.cursor += 1;
                const seen = shell.seen[shell.cursor - 1];
                if (seen.answers >= number) return seen;
            }
            try shell.changed.waitTimeout(shell.io, &shell.mutex, timeout);
        }
    }

    /// The type of the event that answers the message `number`, once it came.
    fn answering(shell: *Shell, number: u64) !c_uint {
        shell.mutex.lockUncancelable(shell.io);
        defer shell.mutex.unlock(shell.io);
        while (true) {
            if (shell.answered.get(number)) |event_type| return event_type;
            try shell.changed.waitTimeout(shell.io, &shell.mutex, timeout);
        }
    }

    /// The number of the first task a runner started, if its event came.
    fn runnerTask(shell: *Shell) ?u64 {
        shell.mutex.lockUncancelable(shell.io);
        defer shell.mutex.unlock(shell.io);
        return shell.runner_task;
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
    defer shell.deinit();
    var recording: sandbox.Recording = .{ .gpa = gpa, .io = s.io };
    defer recording.deinit();
    const settings = try settingsOf(s);
    const gd = h.gd_create(&settings) orelse return error.NoCore;
    defer h.gd_destroy(gd);
    h.gd_record(gd, sandbox.Recording.onLine, &recording);
    var seen = try shell.after(h.gd_start(gd, Shell.onEvent, null, null, null, &shell));
    try expectEqual(@as(u32, h.GD_VIEW_WelcomeConfigureGit), seen.view);
    seen = try shell.after(h.gd_edit_WelcomeConfigureGit_name(gd, seen.window, seen.revision, "Ada Lovelace"));
    seen = try shell.after(h.gd_edit_WelcomeConfigureGit_email(gd, seen.window, seen.revision, "ada@example.com"));
    const welcome = seen.revision;
    const first = seen.window;
    seen = try shell.after(h.gd_send_dialog_submit(gd, seen.window, seen.revision));
    try expectEqual(@as(u32, h.GD_VIEW_NoRepositoriesView), seen.view);
    seen = try shell.after(h.gd_send_repository_addLocal_open(gd, seen.window, seen.revision));
    const path = try s.arena().dupeSentinel(u8, repo, 0);
    seen = try shell.after(h.gd_edit_AddLocalRepositoryDialog_path(gd, seen.window, seen.revision, path));
    seen = try shell.after(h.gd_send_dialog_submit(gd, seen.window, seen.revision));
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);
    // Stale: the event that answers it refuses it.
    try expect(try shell.answering(h.gd_send_dialog_submit(gd, first, welcome)) == h.GD_EVENT_REJECTED);
    const file: h.gd_Path = .{ .path = "a.txt" };
    seen = try shell.after(h.gd_send_changes_file_select(gd, seen.window, seen.revision, &file));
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
    try expect(replay.app.shared.can.contains(.chooseProgram) and !replay.app.shared.can.contains(.notify));

    // Every message replayed, every check holding, the stale one refused again, and nothing broke.
    try expectEqual(std.mem.count(u8, text, "\n") - 1, replay.messages);
    try expectEqual(null, replay.differed);
    try expectEqualStrings("", replay.cut_off);
    try expectEqual(1, replay.refused);
    try expectEqual(.stale, replay.first_refused.?.rejected.reason);
    try expectEqual(null, replay.failed);
    try expectEqual(.shown, replay.last.?);

    // The same view at the same revision, with the diff of the file the session selected, in the
    // window of the repository added, the first, which took it for its own: the line of the result
    // that ended the addition holds the params it took.
    const window = uim.runtime.main_window;
    try expect(std.mem.find(u8, text, "\"reopened\":[{\"Repository\":{\"repository\":\"") != null);
    try expectEqual(recorded.revision, replay.rt.revisionOf(window).?);
    try expectEqual(1, replay.rt.depth(window));
    try expectEqual(.ChangesView, replay.rt.top(window).?.view);
    try expectEqual(null, replay.rt.waiting(window));
    const shown = replay.rt.refresh().shown.window(window).?;
    const diff = switch (shown.top().?.view_model.ChangesView.diff) {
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
    // The report names each window: the one window, of none at first, which took the repository
    // added.
    try expect(std.mem.find(u8, out.written(), "window 1, Repository:\n  views: ChangesView\n") != null);
    try expect(std.mem.find(u8, out.written(), "window 2") == null);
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
    defer shell.deinit();
    var recording: sandbox.Recording = .{ .gpa = gpa, .io = s.io };
    defer recording.deinit();
    const settings = try settingsOf(s);
    const gd = h.gd_create(&settings) orelse return error.NoCore;
    defer h.gd_destroy(gd);
    h.gd_record(gd, sandbox.Recording.onLine, &recording);

    var seen = try shell.after(h.gd_start(gd, Shell.onEvent, null, null, null, &shell));
    seen = try shell.after(h.gd_edit_WelcomeConfigureGit_name(gd, seen.window, seen.revision, "Ada Lovelace"));
    seen = try shell.after(h.gd_edit_WelcomeConfigureGit_email(gd, seen.window, seen.revision, "ada@example.com"));
    seen = try shell.after(h.gd_send_dialog_submit(gd, seen.window, seen.revision));
    seen = try shell.after(h.gd_send_repository_addLocal_open(gd, seen.window, seen.revision));
    const path = try s.arena().dupeSentinel(u8, repo, 0);
    seen = try shell.after(h.gd_edit_AddLocalRepositoryDialog_path(gd, seen.window, seen.revision, path));
    seen = try shell.after(h.gd_send_dialog_submit(gd, seen.window, seen.revision));
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);

    // A file written in an editor: the run of `Folder.Watch` starts `ReadChanges`, the only task
    // a runner starts here, with no remote to fetch. The file is written again until it does, the
    // watch being on by then.
    var written: usize = 0;
    while (shell.runnerTask() == null) : (written += 1) {
        if (written == 40) return error.TestNothingStarted;
        try s.write("work/b.txt", "b\n");
        try s.io.sleep(.fromMilliseconds(250), .awake);
    }
    try expect(recording.holds("ReadChanges"));
    // The read ends with nothing in flight, after the runner's message that started it.
    seen = try shell.after(shell.runnerTask().?);
    const text = try recording.copy();
    defer gpa.free(text);

    var reader = try replay_tool.Log.Reader.init(gpa, text);
    defer reader.deinit();
    const replay = try replay_tool.Replay.run(gpa, &reader);
    defer replay.destroy();
    try expectEqual(std.mem.count(u8, text, "\n") - 1, replay.messages);
    try expectEqual(null, replay.differed);
    try expectEqual(null, replay.failed);
    // Nothing is refused: a start of the read while one runs is taken, and reads once more.
    try expectEqual(null, replay.first_refused);
    // The replay read what the session read: the file written outside is a change.
    const shown = replay.rt.refresh().shown.window(seen.window).?;
    const files = shown.top().?.view_model.ChangesView.files orelse return error.TestExpectedFiles;
    const listed = for (files) |file| {
        if (std.mem.eql(u8, file.path, "b.txt")) break true;
    } else false;
    try expect(listed);
}

test "the text of no log is refused" {
    try std.testing.expectError(error.UnknownField, replay_tool.Log.Reader.init(gpa, "{\"messages\":[]}\n"));
    try std.testing.expectError(error.NoFirstLine, replay_tool.Log.Reader.init(gpa, ""));
}
