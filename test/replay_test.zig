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
const recorder = @import("recorder.zig");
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
const Events = struct {
    seen: recorder.Records(Seen) = .{},
    /// The type of each event, by the number of the message it answers.
    answered: std.AutoHashMapUnmanaged(u64, c_uint) = .empty,
    /// The number of the first message of a runner that started a task, once its event came.
    runner_task: ?u64 = null,

    /// The view of the one window, by its id, which a message to it names.
    const Seen = struct { answers: u64, window: u64, view: u32, revision: u64 };

    fn deinit(e: *Events) void {
        e.seen.deinit(gpa);
        e.answered.deinit(gpa);
    }

    fn onEvent(ctx: ?*anyopaque, event: [*c]const h.gd_event) callconv(.c) void {
        const shell: *Shell = @ptrCast(@alignCast(ctx.?));
        defer h.gd_release_event(event);
        const e = shell.lock();
        defer shell.unlock();
        const answers = event.*.answers;
        e.answered.put(gpa, answers.number, event.*.type) catch @panic("out of memory");
        if (answers.sender == h.GD_SENDER_RUNNER) {
            if (answers.message == h.GD_MESSAGE_POST_TASK and e.runner_task == null)
                e.runner_task = answers.number;
            return;
        }
        if (event.*.type != h.GD_EVENT_SHOWN or event.*.shown.*.running_len != 0) return;
        // The window in front, as a person sees it: the start's first, which takes the repository
        // added for its own.
        const window = recorder.frontOf(recorder.windowsOf(event.*.shown)) orelse return;
        if (window.stack_len == 0) return;
        e.seen.add(gpa, .{
            .answers = answers.number,
            .window = window.id,
            .view = h.gd_top(window).*.view_id,
            .revision = window.revision,
        });
    }

    fn after(e: *Events, number: u64) !?Seen {
        return e.seen.next(number, answersFrom);
    }

    fn answersFrom(number: u64, seen: Seen) bool {
        return seen.answers >= number;
    }

    fn answering(e: *Events, number: u64) ?c_uint {
        return e.answered.get(number);
    }
};
const Shell = recorder.Recorder(Events);

/// The view shown with nothing in flight once the message `number` was handled: the first that
/// answers it or a later message, an executor's that ends what it began among them.
fn after(shell: *Shell, number: u64) !Events.Seen {
    return shell.wait(number, Events.after);
}

/// The type of the event that answers the message `number`, once it came.
fn answering(shell: *Shell, number: u64) !c_uint {
    return shell.wait(number, Events.answering);
}

/// The number of the first task a runner started, if its event came.
fn runnerTask(shell: *Shell) ?u64 {
    defer shell.unlock();
    return shell.lock().runner_task;
}

/// What the recording shell can do: every case, so a replay that made its app core without
/// them would offer other actions, and its checks would differ.
const can = [_]h.gd_ShellCan{h.GD_ShellCan_chooseProgram};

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

    var shell: Shell = .{ .io = s.io, .seen = .{} };
    defer shell.seen.deinit();
    var recording: sandbox.Recording = .{ .gpa = gpa, .io = s.io };
    defer recording.deinit();
    const settings = try recorder.settingsOf(s, &can);
    const gd = h.gd_create(&settings, null) orelse return error.NoCore;
    defer h.gd_destroy(gd);
    h.gd_record(gd, sandbox.Recording.onLine, &recording);
    var seen = try after(&shell, h.gd_start(gd, Events.onEvent, null, null, null, &shell));
    try expectEqual(@as(u32, h.GD_VIEW_WelcomeConfigureGit), seen.view);
    seen = try after(&shell, h.gd_edit_WelcomeConfigureGit_name(gd, seen.window, seen.revision, "Ada Lovelace"));
    seen = try after(&shell, h.gd_edit_WelcomeConfigureGit_email(gd, seen.window, seen.revision, "ada@example.com"));
    const welcome = seen.revision;
    const first = seen.window;
    seen = try after(&shell, h.gd_send_dialog_submit(gd, seen.window, seen.revision));
    try expectEqual(@as(u32, h.GD_VIEW_NoRepositoriesView), seen.view);
    seen = try after(&shell, h.gd_send_repository_addLocal_open(gd, seen.window, seen.revision));
    const path = try s.arena().dupeSentinel(u8, repo, 0);
    seen = try after(&shell, h.gd_edit_AddLocalRepositoryDialog_path(gd, seen.window, seen.revision, path));
    seen = try after(&shell, h.gd_send_dialog_submit(gd, seen.window, seen.revision));
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);
    // Stale: the event that answers it refuses it.
    try expect(try answering(&shell, h.gd_send_dialog_submit(gd, first, welcome)) == h.GD_EVENT_REJECTED);
    const file: h.gd_Path = .{ .path = "a.txt" };
    seen = try after(&shell, h.gd_send_changes_file_select(gd, seen.window, seen.revision, &file));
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
    try std.testing.expectEqualSlices(ShellCan, &.{.chooseProgram}, settings.can);
    // And the build of the core that recorded it, which the replay is built from too.
    try expect(uim.typed.eql(core.Project.build, reader.build));
    const replay = try replay_tool.Replay.run(gpa, &reader);
    defer replay.destroy();
    try expect(replay.builds() == .same or replay.builds() == .same_commit);
    // The app core of the replay can do what the recording shell could, and offers what it offered.
    try expect(replay.app.shared.can.contains(.chooseProgram));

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
    try expect(std.mem.find(u8, out.written(), "\nthe shell could: chooseProgram\n") != null);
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

        // Replayed on another build, the report says so at its start and where the replay stopped.
        const recorded_on = reader.build orelse return error.TestExpectedBuild;
        replay.replayed_on = "0000000";
        try expectEqual(.other, replay.builds());
        var other: Io.Writer.Allocating = .init(gpa);
        defer other.deinit();
        try replay.report(&other.writer);
        const start = try std.fmt.allocPrint(gpa, "\nbuild: recorded on {s}, replayed on 0000000: the builds " ++
            "differ\n", .{recorded_on});
        defer gpa.free(start);
        try expect(std.mem.find(u8, other.written(), start) != null);
        const stop = try std.fmt.allocPrint(gpa, "\n  recorded on build {s}, replayed on 0000000: a change " ++
            "between them may lead this message otherwise; replay it on {s}\n", .{ recorded_on, recorded_on });
        defer gpa.free(stop);
        try expect(std.mem.find(u8, other.written(), stop) != null);

        // On the same commit, without changes, it is a fault.
        replay.recorded_on = "0000000";
        try expectEqual(.same, replay.builds());
        var same: Io.Writer.Allocating = .init(gpa);
        defer same.deinit();
        try replay.report(&same.writer);
        try expect(std.mem.find(u8, same.written(), "\n  recorded and replayed on build 0000000: the app " ++
            "decided by something the log does not hold, which is a fault\n") != null);
    }

    // A log that names no build, as one recorded before a log named its build: it replays, and the
    // report says it names none.
    {
        const member = try std.fmt.allocPrint(gpa, "\"build\":\"{s}\",", .{core.Project.build.?});
        defer gpa.free(member);
        const unnamed = try std.mem.replaceOwned(u8, gpa, text, member, "");
        defer gpa.free(unnamed);
        try expect(unnamed.len < text.len);
        var reader = try replay_tool.Log.Reader.init(gpa, unnamed);
        defer reader.deinit();
        try expectEqual(null, reader.build);
        const replay = try replay_tool.Replay.run(gpa, &reader);
        defer replay.destroy();
        try expectEqual(messages, replay.messages);
        try expectEqual(.unnamed, replay.builds());
        var out: Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try replay.report(&out.writer);
        try expect(std.mem.find(u8, out.written(), "\nbuild: the log names none; replayed on ") != null);
    }
}

test "a change from outside a session recorded replays without its watcher" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");

    var shell: Shell = .{ .io = s.io, .seen = .{} };
    defer shell.seen.deinit();
    var recording: sandbox.Recording = .{ .gpa = gpa, .io = s.io };
    defer recording.deinit();
    const settings = try recorder.settingsOf(s, &can);
    const gd = h.gd_create(&settings, null) orelse return error.NoCore;
    defer h.gd_destroy(gd);
    h.gd_record(gd, sandbox.Recording.onLine, &recording);

    var seen = try after(&shell, h.gd_start(gd, Events.onEvent, null, null, null, &shell));
    seen = try after(&shell, h.gd_edit_WelcomeConfigureGit_name(gd, seen.window, seen.revision, "Ada Lovelace"));
    seen = try after(&shell, h.gd_edit_WelcomeConfigureGit_email(gd, seen.window, seen.revision, "ada@example.com"));
    seen = try after(&shell, h.gd_send_dialog_submit(gd, seen.window, seen.revision));
    seen = try after(&shell, h.gd_send_repository_addLocal_open(gd, seen.window, seen.revision));
    const path = try s.arena().dupeSentinel(u8, repo, 0);
    seen = try after(&shell, h.gd_edit_AddLocalRepositoryDialog_path(gd, seen.window, seen.revision, path));
    seen = try after(&shell, h.gd_send_dialog_submit(gd, seen.window, seen.revision));
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);

    // A file written in an editor: the run of `Folder.Watch` starts `ReadChanges`, the only task
    // a runner starts here, with no remote to fetch. The file is written again until it does, the
    // watch being on by then.
    var written: usize = 0;
    while (runnerTask(&shell) == null) : (written += 1) {
        if (written == 40) return error.TestNothingStarted;
        try s.write("work/b.txt", "b\n");
        try s.io.sleep(.fromMilliseconds(250), .awake);
    }
    try expect(recording.holds("ReadChanges"));
    // The read ends with nothing in flight, after the runner's message that started it.
    seen = try after(&shell, runnerTask(&shell).?);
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
