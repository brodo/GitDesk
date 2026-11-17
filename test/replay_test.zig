//! A session recorded through the C ABI, as a shell records one, against a
//! real repository, and replayed by `gitdesk-replay` on the app core alone:
//! the replay ends where the session did, with no git and no executor.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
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
                shell.seen[shell.count] = .{ .view = shown.view_id, .revision = shown.revision };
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
    fn afterMinute(shell: *Shell, gd: anytype) !Seen {
        try sandbox.awaitMinute(h, gd, shell.io);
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

/// The settings of the sandbox as a shell passes them to `gd_create`.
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
    };
}

test "a session a shell recorded replays on the app core to the view it ended on" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n", "Add a");
    try s.write("work/a.txt", "1\ntwo\n3\n");

    var shell: Shell = .{ .io = s.io };
    const settings = try settingsOf(s);
    const gd = h.gd_create(&settings) orelse return error.NoCore;
    defer h.gd_destroy(gd);
    h.gd_record(gd);
    h.gd_start(gd, Shell.onEvent, null, null, &shell);

    // The onboarding, a repository, a message for a view that is gone, and a diff.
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
    seen = try shell.afterMinute(gd);
    h.gd_send_dialog_submit(gd, welcome); // stale: refused
    try shell.refusals(1);
    const file: h.gd_Path = .{ .path = "a.txt" };
    h.gd_send_changes_file_select(gd, seen.revision, &file);
    seen = try shell.next();
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);

    const recorded = h.gd_recorded(gd) orelse return error.NoLog;
    defer h.gd_release_log(recorded);
    const text = recorded.*.text[0..recorded.*.text_len];

    var log = try replay_tool.Log.read(gpa, text);
    defer log.deinit();
    const replay = replay_tool.Replay.run(gpa, &log);
    defer replay.destroy();

    // Every message replayed, the stale one refused again, and nothing broke.
    try expectEqual(log.inputs.items.len, replay.messages);
    try expectEqual(1, replay.refused);
    try expectEqual(.stale, replay.first_refused.?.rejected.reason);
    try expectEqual(null, replay.failed);
    try expectEqual(.shown, replay.last.?);

    // The same view at the same revision, with the diff of the file the session selected.
    try expectEqual(seen.revision, replay.rt.revision);
    try expectEqual(1, replay.rt.depth());
    try expectEqual(.ChangesView, replay.rt.top().?.view);
    try expectEqual(null, replay.rt.waiting());
    const shown = replay.rt.refresh().shown;
    const diff = switch (shown.view_model.ChangesView.diff) {
        .lines => |lines| lines,
        else => return error.TestExpectedLines,
    };
    try expectEqualStrings("a.txt", diff.path);

    // What the tool prints.
    var out: Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try replay.report(&out.writer);
    try expect(std.mem.find(u8, out.written(), "1 refused\n") != null);
    try expect(std.mem.find(u8, out.written(), "\nviews: ChangesView\n") != null);
}

test "a change from outside a session recorded replays without its watcher" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\n", "Add a");

    var shell: Shell = .{ .io = s.io };
    const settings = try settingsOf(s);
    const gd = h.gd_create(&settings) orelse return error.NoCore;
    defer h.gd_destroy(gd);
    h.gd_record(gd);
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
    seen = try shell.afterMinute(gd);

    // A file written in an editor: the run of `Folder.Watch` starts `ReadChanges`, which the
    // session records. The file is written again until it does, the watch being on by then.
    var written: usize = 0;
    while (!try recordedRead(gd)) : (written += 1) {
        if (written == 40) return error.TestNothingRecorded;
        try s.write("work/b.txt", "b\n");
        try s.io.sleep(.fromMilliseconds(250), .awake);
    }
    // The read ends with nothing in flight.
    seen = try shell.next();
    const recorded = h.gd_recorded(gd) orelse return error.NoLog;
    defer h.gd_release_log(recorded);

    var log = try replay_tool.Log.read(gpa, recorded.*.text[0..recorded.*.text_len]);
    defer log.deinit();
    const replay = replay_tool.Replay.run(gpa, &log);
    defer replay.destroy();
    try expectEqual(log.inputs.items.len, replay.messages);
    try expectEqual(null, replay.failed);
    // What is refused again is what the session refused: a start of the read while one runs.
    if (replay.first_refused) |refused| {
        try expectEqual(.post_task, std.meta.activeTag(refused.rejected.message));
        try expectEqual(.already_running, refused.rejected.reason);
    }
    // The replay read what the session read: the file written outside is a change.
    const files = replay.rt.refresh().shown.view_model.ChangesView.files orelse return error.TestExpectedFiles;
    const listed = for (files) |file| {
        if (std.mem.eql(u8, file.path, "b.txt")) break true;
    } else false;
    try expect(listed);
}

/// Whether the session `gd` recorded a start of `ReadChanges` by a run.
fn recordedRead(gd: anytype) !bool {
    const recorded = h.gd_recorded(gd) orelse return error.NoLog;
    defer h.gd_release_log(recorded);
    return std.mem.find(u8, recorded.*.text[0..recorded.*.text_len], "ReadChanges") != null;
}

test "the text of no log is refused" {
    try std.testing.expectError(error.UnknownField, replay_tool.Log.read(gpa, "{\"messages\":[]}"));
}
