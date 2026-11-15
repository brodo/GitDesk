//! GitDesk through its C ABI, as a shell reaches it: the functions the
//! core exports under `gd_`, called through the header `uim-gen` writes,
//! with the real executors and a real repository. The core is created the
//! way a shell creates it, so where its state lives and what git reads
//! come from the environment of the process.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const core = @import("gitdesk_core");
const h = @import("gitdesk_h");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;
extern "c" fn unsetenv(name: [*:0]const u8) c_int;

/// What the core showed, copied out of the C structs of the callback.
const Seen = struct {
    view: u32,
    revision: u64,
    /// The name and the cause of the error that led to the view.
    failed: ?[]const u8 = null,
    cause: []const u8 = "",
    /// Of the changes view: the branch, the changed files and the file whose diff is shown.
    branch: ?[]const u8 = null,
    files: []const File = &.{},
    diff: ?[]const u8 = null,
    diff_can_expand: bool = false,
    form_valid: bool = false,

    const File = struct { path: []const u8, kind: u32, selected: bool };
};

/// The shell of the test: it keeps what `gd_shown` events say.
const Shell = struct {
    gpa: Allocator,
    io: Io,
    arena: std.heap.ArenaAllocator,
    mutex: Io.Mutex = .init,
    changed: Io.Condition = .init,
    seen: std.ArrayList(Seen) = .empty,
    cursor: usize = 0,
    rejected: bool = false,

    const timeout: Io.Timeout = .{ .duration = .{ .raw = .fromSeconds(60), .clock = .awake } };

    fn onEvent(ctx: ?*anyopaque, event: [*c]const h.gd_event) callconv(.c) void {
        const shell: *Shell = @ptrCast(@alignCast(ctx.?));
        shell.mutex.lockUncancelable(shell.io);
        defer {
            shell.mutex.unlock(shell.io);
            shell.changed.broadcast(shell.io);
        }
        switch (event.*.type) {
            h.GD_EVENT_SHOWN => {
                const shown: *const h.gd_shown = event.*.shown;
                // Something is in flight: the view comes again when it is done.
                if (shown.has_busy != 0 or shown.running_len != 0) return;
                shell.seen.append(shell.arena.allocator(), shell.copy(shown) catch @panic("out of memory")) catch
                    @panic("out of memory");
            },
            h.GD_EVENT_REJECTED => {
                std.debug.print("rejected: {s}\n", .{event.*.rejected.*.detail});
                shell.rejected = true;
            },
            else => {},
        }
    }

    fn copy(shell: *Shell, shown: *const h.gd_shown) !Seen {
        const a = shell.arena.allocator();
        var seen: Seen = .{ .view = shown.view_id, .revision = shown.revision };
        if (shown.@"error") |e| {
            seen.failed = std.mem.span(h.gd_error_names[e.*.error_id]);
            seen.cause = try a.dupe(u8, std.mem.span(e.*.cause));
        }
        switch (shown.view_id) {
            h.GD_VIEW_ChangesView => {
                const model: *const h.gd_ChangesModel = @ptrCast(@alignCast(shown.view_model.?));
                if (model.has_branch != 0) seen.branch = try a.dupe(u8, std.mem.span(model.branch));
                if (model.has_files != 0) {
                    const files = try a.alloc(Seen.File, model.files_len);
                    for (files, 0..) |*file, i| file.* = .{
                        .path = try a.dupe(u8, std.mem.span(model.files[i].path)),
                        .kind = model.files[i].kind,
                        .selected = model.files[i].selected != 0,
                    };
                    seen.files = files;
                }
                if (model.has_diff != 0 and model.diff.has_path != 0) {
                    seen.diff = try a.dupe(u8, std.mem.span(model.diff.path));
                    seen.diff_can_expand = model.diff.canExpand != 0;
                }
            },
            h.GD_VIEW_WelcomeConfigureGit => {
                const model: *const h.gd_IdentityModel = @ptrCast(@alignCast(shown.view_model.?));
                seen.form_valid = model.has_form != 0 and model.form.valid != 0;
            },
            else => {},
        }
        return seen;
    }

    /// The next view shown with nothing in flight.
    fn next(shell: *Shell) !Seen {
        shell.mutex.lockUncancelable(shell.io);
        defer shell.mutex.unlock(shell.io);
        while (shell.cursor == shell.seen.items.len) {
            if (shell.rejected) return error.Rejected;
            try shell.changed.waitTimeout(shell.io, &shell.mutex, timeout);
        }
        shell.cursor += 1;
        return shell.seen.items[shell.cursor - 1];
    }
};

/// Sets the environment of the process for one test, and takes it back.
const Environment = struct {
    const names = [_][:0]const u8{
        core.state_dir_variable, "GIT_CONFIG_GLOBAL", "GIT_CONFIG_NOSYSTEM", "GIT_CEILING_DIRECTORIES",
    };

    fn set(s: *Sandbox) !void {
        const values = [names.len][]const u8{ s.state_dir, try s.path("gitconfig"), "1", s.root };
        for (names, values) |name, value| {
            if (setenv(name, try s.arena().dupeSentinel(u8, value, 0), 1) != 0) return error.SetEnvFailed;
        }
    }

    fn restore() void {
        for (names) |name| _ = unsetenv(name);
    }
};

test "a shell reaches the changes of a real repository through the gd_ functions" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n", "Add a");
    try s.write("work/a.txt", "1\n2\n3\n4\n5\nsix\n7\n8\n9\n10\n11\n12\n");
    try s.write("work/new.txt", "new\n");

    try Environment.set(s);
    defer Environment.restore();
    var shell: Shell = .{ .gpa = std.testing.allocator, .io = s.io, .arena = .init(std.testing.allocator) };
    defer shell.arena.deinit();
    const gd = h.gd_create(Shell.onEvent, null, &shell) orelse return error.NoCore;
    defer h.gd_destroy(gd);

    // The first start: the onboarding, whose form the shell fills.
    h.gd_start(gd);
    var seen = try shell.next();
    try expectEqual(@as(u32, h.GD_VIEW_WelcomeConfigureGit), seen.view);
    try expect(!seen.form_valid);
    const identity: h.gd_IdentityFields = .{
        .has_name = 1,
        .name = "Ada Lovelace",
        .has_email = 1,
        .email = "ada@example.com",
    };
    h.gd_edit(gd, seen.revision, h.GD_FORM_WelcomeConfigureGit, &identity);
    seen = try shell.next();
    try expect(seen.form_valid);
    h.gd_send(gd, seen.revision, seen.view, h.GD_ACTION_dialog_submit, null);
    seen = try shell.next();
    try expectEqual(@as(u32, h.GD_VIEW_NoRepositoriesView), seen.view);
    try expect(try s.exists("state/state.json")); // where the environment says
    try expect(std.mem.find(u8, try s.read("gitconfig"), "Ada Lovelace") != null);

    // The dialog that adds a repository, with the path a folder picker would give.
    h.gd_send(gd, seen.revision, seen.view, h.GD_ACTION_repository_addLocal_open, null);
    seen = try shell.next();
    try expectEqual(@as(u32, h.GD_VIEW_AddLocalRepositoryDialog), seen.view);
    const path: h.gd_PathFields = .{ .has_path = 1, .path = try s.arena().dupeSentinel(u8, repo, 0) };
    h.gd_edit(gd, seen.revision, h.GD_FORM_AddLocalRepositoryDialog, &path);
    seen = try shell.next();
    h.gd_send(gd, seen.revision, seen.view, h.GD_ACTION_dialog_submit, null);

    // The changes of the repository, as git has them.
    seen = try shell.next();
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);
    try expectEqual(null, seen.failed);
    try expectEqualStrings("main", seen.branch.?);
    try expectEqual(2, seen.files.len);
    try expectEqualStrings("a.txt", seen.files[0].path);
    try expectEqual(@as(u32, h.GD_ChangeKind_modified), seen.files[0].kind);
    try expectEqualStrings("new.txt", seen.files[1].path);
    try expectEqual(@as(u32, h.GD_ChangeKind_new), seen.files[1].kind);
    try expectEqual(null, seen.diff);

    // Selecting a file loads its diff.
    const file: h.gd_Path = .{ .path = "a.txt" };
    h.gd_send(gd, seen.revision, seen.view, h.GD_ACTION_changes_file_select, &file);
    seen = try shell.next();
    try expectEqualStrings("a.txt", seen.diff.?);
    try expect(seen.diff_can_expand);
    try expect(seen.files[0].selected and !seen.files[1].selected);
}
