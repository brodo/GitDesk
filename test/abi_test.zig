//! GitDesk through its C ABI, as a shell reaches it: the functions the
//! core exports under `gd_`, called through the header `uim-gen` writes,
//! with the real executors and a real repository. The core is created the
//! way a shell creates it: with the folder of its state, the git program
//! and what git runs with in `gd_settings`. The test fills the settings; it
//! sets nothing in the environment of the process.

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

comptime {
    // The core exports the gd_ functions the header declares.
    _ = core;
}

/// What the core showed, copied out of the C structs of the event, which
/// the test then gives back.
const Seen = struct {
    /// The number of the message the event answers.
    answers: u64,
    /// The one window the event lists, by its id, which a message to it names.
    window: u64,
    /// The top view, and the one at the bottom of the stack.
    view: u32,
    bottom: u32,
    revision: u64,
    /// The name and the cause of the error that led to the view.
    failed: ?[]const u8 = null,
    cause: []const u8 = "",
    /// Of the changes view: the branch, the changed files and the file whose diff is shown.
    branch: ?[]const u8 = null,
    files: []const File = &.{},
    /// The case of the diff area, and the file of a diff with lines.
    diff_area: u32 = 0,
    diff: ?[]const u8 = null,
    /// The rows of the diff the view model carries, and how many the diff has.
    rows: []const Row = &.{},
    rows_total: u32 = 0,
    /// The row after the last hunk, where lines are hidden below it.
    end: ?Row = null,
    form_valid: bool = false,
    form_edits: u64 = 0,
    /// Of the changes view: an option of the filter is on.
    filter_option_on: bool = false,
    /// Of the changes view: the rows of the sidebar.
    areas: []const AreaItem = &.{},
    /// Of the changes view: the rows of the sidebar's branches.
    branches: []const BranchRow = &.{},
    /// Of the changes view: how many rows the sidebar's remote branches have.
    remote_branches: usize = 0,

    const File = struct { path: []const u8, kind: u32, selected: bool };
    const AreaItem = struct { area: u32, selected: bool, badge: ?[]const u8 };
    const BranchRow = struct { kind: u32, id: []const u8, name: []const u8, parent: ?u32, current: bool };
    const Row = struct { kind: u32, text: []const u8, old: ?u32, new: ?u32, expansion: u32, above: u32 };

    fn row(a: Allocator, from: h.gd_DiffRow) !Row {
        return .{
            .kind = from.kind,
            .text = try a.dupe(u8, std.mem.span(from.text)),
            .old = if (from.has_oldLine != 0) from.oldLine else null,
            .new = if (from.has_newLine != 0) from.newLine else null,
            .expansion = from.expansion,
            .above = from.above,
        };
    }
};

/// The shell of the test: it keeps what `gd_shown` events with nothing in flight say, with the
/// message each answers, and passes over one that answers a runner's message, such as the time
/// the run of `Clock.Minute` posts, whenever it comes
/// (docs/adr/index.md#0199).
/// The window of `shown` in front, as a person sees it: the one whose `front` is the greatest.
pub fn frontOf(shown: *const h.gd_shown) ?*const h.gd_window {
    var front: ?*const h.gd_window = null;
    if (shown.windows_len == 0) return null;
    const windows: [*]const h.gd_window = @ptrCast(shown.windows);
    for (0..shown.windows_len) |i| {
        const w = &windows[i];
        if (front == null or w.front > front.?.front) front = w;
    }
    return front;
}

const Shell = struct {
    gpa: Allocator,
    io: Io,
    arena: std.heap.ArenaAllocator,
    mutex: Io.Mutex = .init,
    changed: Io.Condition = .init,
    seen: std.ArrayList(Seen) = .empty,
    cursor: usize = 0,
    rejected: bool = false,
    /// What each blocking request was doing, as `gd_blocking(event)->doing` said it.
    doing: std.ArrayList([]const u8) = .empty,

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
                // The window in front, as a person sees it; none while the start loads.
                const id: u64 = if (frontOf(shown)) |front| front.id else 0;
                if (@as(?*const h.gd_running, h.gd_blocking(event, id))) |blocking|
                    shell.did(std.mem.span(blocking.doing));
                const front = frontOf(shown) orelse return;
                // Something is in flight: the view comes again when it is done.
                if (shown.running_len != 0) return;
                if (front.stack_len == 0) return;
                // A runner's message is none of the test's.
                if (event.*.answers.sender == h.GD_SENDER_RUNNER) return;
                shell.seen.append(shell.arena.allocator(), shell.copy(event) catch @panic("out of memory")) catch
                    @panic("out of memory");
            },
            h.GD_EVENT_REJECTED => {
                std.debug.print("rejected: {s}\n", .{event.*.rejected.*.detail});
                shell.rejected = true;
            },
            else => {},
        }
    }

    /// Keeps `doing`, once while it stays the same.
    fn did(shell: *Shell, doing: []const u8) void {
        const a = shell.arena.allocator();
        if (shell.doing.items.len != 0 and std.mem.eql(u8, shell.doing.items[shell.doing.items.len - 1], doing)) return;
        shell.doing.append(a, a.dupe(u8, doing) catch @panic("out of memory")) catch @panic("out of memory");
    }

    fn copy(shell: *Shell, event: *const h.gd_event) !Seen {
        const a = shell.arena.allocator();
        const shown: *const h.gd_window = frontOf(event.shown).?;
        const top: *const h.gd_open_view = h.gd_top(shown);
        var seen: Seen = .{
            .answers = event.answers.number,
            .window = shown.id,
            .view = top.view_id,
            .bottom = shown.stack[0].view_id,
            .revision = shown.revision,
        };
        if (shown.@"error") |e| {
            seen.failed = std.mem.span(h.gd_error_name(e.*.error_id));
            seen.cause = try a.dupe(u8, std.mem.span(e.*.cause));
        }
        if (@as(?*const h.gd_form, shown.form)) |form| {
            seen.form_valid = form.valid != 0;
            seen.form_edits = form.edits;
        }
        // The changes view wherever it is in the stack: under a popover too, which the shell draws
        // it from.
        const model: *const h.gd_ChangesModel = h.gd_shown_ChangesView(shown) orelse return seen;
        seen.filter_option_on = model.filterOptionOn != 0;
        const areas = try a.alloc(Seen.AreaItem, model.sidebar.areas_len);
        for (areas, 0..) |*item, i| {
            const row = model.sidebar.areas[i];
            item.* = .{
                .area = row.area,
                .selected = row.selected != 0,
                .badge = if (row.has_badge != 0) try a.dupe(u8, std.mem.span(row.badge)) else null,
            };
        }
        seen.areas = areas;
        const branches = try a.alloc(Seen.BranchRow, model.sidebar.branches_len);
        for (branches, 0..) |*item, i| {
            const row = model.sidebar.branches[i];
            item.* = .{
                .kind = row.kind,
                .id = try a.dupe(u8, std.mem.span(row.id)),
                .name = try a.dupe(u8, std.mem.span(row.name)),
                .parent = if (row.has_parent != 0) row.parent else null,
                .current = row.current != 0,
            };
        }
        seen.branches = branches;
        seen.remote_branches = model.sidebar.remoteBranches_len;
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
        // The diff area is a union: the pointer of the case its tag names is set.
        seen.diff_area = model.diff.tag;
        if (model.diff.tag == h.GD_DiffArea_lines) {
            const diff: *const h.gd_DiffView = model.diff.lines;
            seen.diff = try a.dupe(u8, std.mem.span(diff.path));
            seen.rows_total = diff.lines.total;
            const rows = try a.alloc(Seen.Row, diff.lines.items_len);
            for (rows, 0..) |*row, i| row.* = try Seen.row(a, diff.lines.items[i]);
            seen.rows = rows;
            if (diff.has_end != 0) seen.end = try Seen.row(a, diff.end);
        }
        return seen;
    }

    /// The view shown with nothing in flight once the message `number` was handled: the first
    /// that answers it or a later message, an executor's that ends what it began among them.
    fn after(shell: *Shell, number: u64) !Seen {
        shell.mutex.lockUncancelable(shell.io);
        defer shell.mutex.unlock(shell.io);
        while (true) {
            while (shell.cursor < shell.seen.items.len) {
                shell.cursor += 1;
                const seen = shell.seen.items[shell.cursor - 1];
                if (seen.answers >= number) return seen;
            }
            if (shell.rejected) return error.Rejected;
            try shell.changed.waitTimeout(shell.io, &shell.mutex, timeout);
        }
    }
};

/// The settings of the sandbox as a shell passes them to `gd_create`, in
/// the sandbox's arena: its folder of the state, the git the harness found,
/// and what git runs with, a home and a config home in the sandbox among it.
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

test "a core is not created without the folder of its state or git" {
    const s = try Sandbox.create();
    defer s.destroy();
    const complete = try settingsOf(s);
    var no_state = complete;
    no_state.stateDir = null;
    try expectEqual(null, h.gd_create(&no_state));
    var relative_state = complete;
    relative_state.stateDir = "state";
    try expectEqual(null, h.gd_create(&relative_state));
    var no_git = complete;
    no_git.git = null;
    try expectEqual(null, h.gd_create(&no_git));
    var git_by_name = complete;
    git_by_name.git = "git";
    try expectEqual(null, h.gd_create(&git_by_name));
    h.gd_destroy(h.gd_create(&complete) orelse return error.NoCore);
    try expect(!try s.exists("state/state.json")); // nothing happens until gd_start
}

test "a shell reaches the changes of a real repository through the gd_ functions" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n", "Add a");
    try s.write("work/a.txt", "1\n2\n3\n4\n5\nsix\n7\n8\n9\n10\n11\n12\n");
    try s.write("work/new.txt", "new\n");

    var shell: Shell = .{ .gpa = std.testing.allocator, .io = s.io, .arena = .init(std.testing.allocator) };
    defer shell.arena.deinit();
    // The core copies the settings when it is created.
    const settings = try settingsOf(s);
    const gd = h.gd_create(&settings) orelse return error.NoCore;
    defer h.gd_destroy(gd);

    // The first start: the onboarding, whose form the shell fills.
    var seen = try shell.after(h.gd_start(gd, Shell.onEvent, null, null, null, &shell));
    try expectEqual(@as(u32, h.GD_VIEW_WelcomeConfigureGit), seen.view);
    try expect(!seen.form_valid);
    seen = try shell.after(h.gd_edit_WelcomeConfigureGit_name(gd, seen.window, seen.revision, "Ada Lovelace"));
    try expect(!seen.form_valid); // no email yet
    seen = try shell.after(h.gd_edit_WelcomeConfigureGit_email(gd, seen.window, seen.revision, "ada@example.com"));
    try expect(seen.form_valid);
    try expectEqual(2, seen.form_edits);
    seen = try shell.after(h.gd_send_dialog_submit(gd, seen.window, seen.revision));
    try expectEqual(@as(u32, h.GD_VIEW_NoRepositoriesView), seen.view);
    try expect(try s.exists("state/state.json")); // where the settings say
    try expect(std.mem.find(u8, try s.read(sandbox.global_config), "Ada Lovelace") != null);

    // The dialog that adds a repository, with the path a folder picker would give.
    seen = try shell.after(h.gd_send_repository_addLocal_open(gd, seen.window, seen.revision));
    try expectEqual(@as(u32, h.GD_VIEW_AddLocalRepositoryDialog), seen.view);
    const path = try s.arena().dupeSentinel(u8, repo, 0);
    seen = try shell.after(h.gd_edit_AddLocalRepositoryDialog_path(gd, seen.window, seen.revision, path));

    // The changes of the repository, as git has them.
    seen = try shell.after(h.gd_send_dialog_submit(gd, seen.window, seen.revision));
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);
    try expectEqual(null, seen.failed);
    try expectEqualStrings("main", seen.branch.?);
    try expectEqual(2, seen.files.len);
    try expectEqualStrings("a.txt", seen.files[0].path);
    try expectEqual(@as(u32, h.GD_ChangeKind_modified), seen.files[0].kind);
    try expectEqualStrings("new.txt", seen.files[1].path);
    try expectEqual(@as(u32, h.GD_ChangeKind_new), seen.files[1].kind);
    try expectEqual(null, seen.diff);
    try expectEqual(@as(u32, h.GD_DiffArea_nothingSelected), seen.diff_area);

    // The sidebar lists the areas, the changes selected with the count of the changed files, and
    // `area.select` goes to one with the area its payload names.
    try expectEqual(2, seen.areas.len);
    try expectEqual(@as(u32, h.GD_Area_changes), seen.areas[0].area);
    try expect(seen.areas[0].selected and !seen.areas[1].selected);
    try expectEqualStrings("2", seen.areas[0].badge.?);
    try expectEqual(null, seen.areas[1].badge);
    // Under them, the section Branches lists the branch checked out (ADR 0215).
    try expectEqualStrings("Branches", h.GD_TEXT_branches);
    try expectEqual(1, seen.branches.len);
    try expectEqual(@as(u32, h.GD_BranchRowKind_branch), seen.branches[0].kind);
    try expectEqualStrings("refs/heads/main", seen.branches[0].id);
    try expectEqualStrings("main", seen.branches[0].name);
    try expectEqual(null, seen.branches[0].parent);
    try expect(seen.branches[0].current);
    // The section Remote Branches has no row: the repository has no remote.
    try expectEqualStrings("Remote Branches", h.GD_TEXT_remote_branches);
    try expectEqual(0, seen.remote_branches);
    try expect(h.GD_BranchRowKind_remote != h.GD_BranchRowKind_branch);
    try expectEqualStrings("History", std.mem.span(h.gd_Area_text(h.GD_Area_history)));
    const history: h.gd_AreaChoice = .{ .area = h.GD_Area_history };
    seen = try shell.after(h.gd_send_area_select(gd, seen.window, seen.revision, &history));
    try expectEqual(@as(u32, h.GD_VIEW_HistoryView), seen.view);
    const changes: h.gd_AreaChoice = .{ .area = h.GD_Area_changes };
    seen = try shell.after(h.gd_send_area_select(gd, seen.window, seen.revision, &changes));
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.view);

    // Selecting a file loads its diff.
    const file: h.gd_Path = .{ .path = "a.txt" };
    seen = try shell.after(h.gd_send_changes_file_select(gd, seen.window, seen.revision, &file));
    try expectEqual(@as(u32, h.GD_DiffArea_lines), seen.diff_area);
    try expectEqualStrings("a.txt", seen.diff.?);
    try expect(seen.files[0].selected and !seen.files[1].selected);

    // The lines of the diff: a header, three lines of context, the change, three more.
    try expectEqual(9, seen.rows_total);
    try expectEqual(9, seen.rows.len);
    try expectEqual(@as(u32, h.GD_DiffRowKind_hunk), seen.rows[0].kind);
    try expectEqualStrings("@@ -3,7 +3,7 @@", seen.rows[0].text);
    // Lines of the file are above the hunk and below it: its header grows it up, and the row after
    // it grows it down.
    try expectEqual(@as(u32, h.GD_HunkExpansion_up), seen.rows[0].expansion);
    try expectEqual(@as(u32, h.GD_HunkExpansion_none), seen.rows[1].expansion);
    const end = seen.end orelse return error.NoEnd;
    try expectEqual(@as(u32, h.GD_HunkExpansion_down), end.expansion);
    try expectEqual(.{ @as(u32, h.GD_DiffRowKind_hunk), 0 }, .{ end.kind, end.above });
    try expectEqual(@as(u32, h.GD_DiffRowKind_removed), seen.rows[4].kind);
    try expectEqualStrings("6", seen.rows[4].text);
    try expectEqual(.{ 6, null }, .{ seen.rows[4].old, seen.rows[4].new });
    try expectEqual(@as(u32, h.GD_DiffRowKind_added), seen.rows[5].kind);
    try expectEqualStrings("six", seen.rows[5].text);

    // A range of them, as a virtualized list reads it.
    const range = h.gd_slice(gd, seen.window, seen.revision, h.GD_LIST_diffLines, 4, 100) orelse return error.NoRange;
    try expectEqual(5, range.*.items_len);
    const items: [*]const h.gd_DiffRow = h.gd_items_diffLines(range) orelse return error.NoItems;
    try expectEqualStrings("six", std.mem.span(items[1].text));
    try expectEqual(@as(u32, 9), items[4].newLine);
    h.gd_release_range(range);
    try expectEqual(null, h.gd_slice(gd, seen.window, seen.revision + 1, h.GD_LIST_diffLines, 0, 10)); // stale

    // The working tree changes behind the app's back; the app becomes active again.
    try s.write("work/a.txt", "1\n2\n3\n4\n5\nsix\n7\n8\n9\n10\n11\ntwelve\n");
    try s.write("work/more.txt", "more\n");
    seen = try shell.after(h.gd_send_app_activated(gd, seen.window, seen.revision));
    try expectEqual(3, seen.files.len);
    try expectEqualStrings("more.txt", seen.files[1].path);
    try expectEqualStrings("a.txt", seen.diff.?); // still selected, and read again
    try expectEqual(13, seen.rows_total);
    try expectEqualStrings("twelve", seen.rows[12].text);

    // The filter's popover over the changes: the list under it follows an option toggled in it,
    // read from the entry of the changes view in the same event.
    seen = try shell.after(h.gd_send_changesFilter_open(gd, seen.window, seen.revision));
    try expectEqual(@as(u32, h.GD_VIEW_ChangesFilterPopover), seen.view);
    try expectEqual(@as(u32, h.GD_VIEW_ChangesView), seen.bottom);
    try expectEqual(3, seen.files.len);
    try expect(!seen.filter_option_on);
    const new_files: h.gd_FilterOptionToggle = .{ .filterOption = h.GD_FilterOption_new };
    seen = try shell.after(h.gd_send_changesFilter_toggle(gd, seen.window, seen.revision, &new_files));
    try expectEqual(@as(u32, h.GD_VIEW_ChangesFilterPopover), seen.view);
    try expect(seen.filter_option_on);
    try expectEqual(2, seen.files.len);
    try expectEqualStrings("more.txt", seen.files[0].path);
    try expectEqualStrings("new.txt", seen.files[1].path);

    // What the blocking requests were doing, in the app's words, as a busy overlay shows it.
    shell.mutex.lockUncancelable(shell.io);
    defer shell.mutex.unlock(shell.io);
    // The start's comes first: the event lists the window while it waits for it before its first view.
    try expectEqual(3, shell.doing.items.len);
    try expectEqualStrings("Starting\u{2026}", shell.doing.items[0]);
    try expectEqualStrings("Saving your name and email\u{2026}", shell.doing.items[1]);
    try expectEqualStrings("Adding the repository\u{2026}", shell.doing.items[2]);
}
