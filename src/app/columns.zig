//! The dialog Edit Columns: the workflow states the settings name, a column each of the board,
//! which the person renames in place, adds, removes and moves, and Save writes to the work tree's
//! `.gitissuez` with the issues of a state renamed (`Git.EditWorkflowStates`, docs/decisions.md).
//! Its form holds the list (`EditColumnsFields`), each row with the state it was as the dialog
//! opened. The functions are the window's (`core.Window`), which names each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const texts = @import("texts.zig");
const forms = @import("forms.zig");
const M = core.M;
const t = core.t;
const Rt = core.Rt;
const must = uim.must;
const eql = core.eql;
/// The model of the window whose dialog it is.
const Window = core.Window;

/// The workflow states the settings name, of the issues read: the first of their states.
fn configured(read: t.Issues) []const []const u8 {
    return read.workflowStates[0..@min(read.configuredStates, read.workflowStates.len)];
}

/// The rows of the dialog's list, as its form holds them; none while it is not open.
fn rowsOf(app: *const Window) []const t.WorkflowColumn {
    const values = app.forms.get(.EditColumnsDialog) orelse return &.{};
    return values.columns orelse &.{};
}

/// The dialog opens with the states the settings name, in their order, each as it is.
pub fn presetColumns(app: *Window) void {
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const states = configured(app.issues.get() orelse .{});
    const rows = must(arena.allocator().alloc(t.WorkflowColumn, states.len));
    for (rows, states) |*row, state| row.* = .{ .name = state, .was = state };
    app.forms.edit(.EditColumnsDialog, .{ .columns = rows });
}

/// `prepare` of `Op.EditColumns`: a row removed or moved is one of the list, which keeps one at
/// least, and a row moved lands before one of it, or last, somewhere else than where it is.
pub fn columnsEditable(app: *const Window, call: Rt.Call(.@"Op.EditColumns")) Rt.Prepared(.@"Op.EditColumns") {
    const count = rowsOf(app).len;
    switch (call.action) {
        .@"issues.columns.add" => {},
        .@"issues.columns.remove" => |choice| {
            if (choice.column >= count) return invalid("the list has no such row");
            if (count == 1) return invalid("the list names one workflow state at least");
        },
        .@"issues.columns.move" => |move| {
            const before = move.beforeColumn orelse count;
            if (move.column >= count or before > count) return invalid("the list has no such row");
            if (before == move.column or before == move.column + 1) return invalid("the row is there already");
        },
    }
    return .{ .request = {} };
}

fn invalid(cause: []const u8) Rt.Prepared(.@"Op.EditColumns") {
    return .{ .fail = .{ .name = .@"Input.Invalid", .cause = cause } };
}

/// The list as `action` changes it, which `prepare` checked: a state added last, named as no row
/// is, a row removed, or a row moved before another or last.
pub fn editColumns(app: *Window, action: M.CallAction(.@"Op.EditColumns")) void {
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    // A copy: the store frees what it held as it takes the list.
    const rows = uim.typed.clone(a, rowsOf(app));
    var list: std.ArrayList(t.WorkflowColumn) = .empty;
    must(list.appendSlice(a, rows));
    switch (action) {
        .@"issues.columns.add" => must(list.append(a, .{ .name = unusedName(a, rows) })),
        .@"issues.columns.remove" => |choice| _ = list.orderedRemove(choice.column),
        .@"issues.columns.move" => |move| {
            const row = list.orderedRemove(move.column);
            const before = move.beforeColumn orelse rows.len;
            must(list.insert(a, if (before > move.column) before - 1 else before, row));
        },
    }
    app.forms.edit(.EditColumnsDialog, .{ .columns = list.items });
}

/// The first name of a state added that no row of `rows` has (`texts.newState`).
fn unusedName(a: Allocator, rows: []const t.WorkflowColumn) []const u8 {
    var n: usize = 1;
    while (true) : (n += 1) {
        const name = texts.newState(a, n);
        for (rows) |row| {
            if (eql(forms.trimmed(row.name), name)) break;
        } else return name;
    }
}

/// The request of `Op.EditWorkflowStates`: the states of the list, each without the white space
/// around it, and a rename of each row that was a state the settings name and is named otherwise
/// now; the first row that was a state takes its issues. All in `a`.
pub fn workflowStatesEdit(a: Allocator, app: *const Window) t.WorkflowStatesEdit {
    const rows = rowsOf(app);
    const before = configured(app.issues.get() orelse .{});
    const states = must(a.alloc([]const u8, rows.len));
    var renames: std.ArrayList(t.WorkflowRename) = .empty;
    for (states, rows, 0..) |*state, row, i| {
        state.* = forms.trimmed(row.name);
        const was = row.was orelse continue;
        if (!forms.contains(before, was) or eql(was, state.*)) continue;
        const first = for (rows[0..i]) |earlier| {
            if (earlier.was) |other| if (eql(other, was)) break false;
        } else true;
        if (first) must(renames.append(a, .{ .from = was, .to = state.* }));
    }
    return uim.typed.clone(a, t.WorkflowStatesEdit{ .states = states, .renames = renames.items });
}

/// The list holds the states the settings name, each as it was: Save would change nothing.
pub fn columnsUnchanged(app: *const Window) bool {
    const rows = rowsOf(app);
    const states = configured(app.issues.get() orelse .{});
    if (rows.len != states.len) return false;
    for (rows, states) |row, state| {
        if (!eql(forms.trimmed(row.name), state) or !core.optionalEql(row.was, state)) return false;
    }
    return true;
}

/// The view model of the dialog: a row per state of the list, with why it is refused, and what
/// becomes of the open issues of a state it removes.
pub fn editColumnsModel(a: Allocator, app: *const Window) t.EditColumnsModel {
    const rows = rowsOf(app);
    const items = must(a.alloc(t.ColumnRow, rows.len));
    for (items, rows, 0..) |*item, row, i| item.* = .{
        .name = row.name,
        .refused = forms.columnRefusal(a, rows, i),
    };
    return .{
        .title = M.texts.edit_columns,
        .primary = M.texts.save_columns,
        .columns = items,
        .removes = rows.len > 1,
        .note = removedNote(a, app.issues.get() orelse .{}, rows),
    };
}

/// What the dialog says of the states the settings name that no row was or is named, where open
/// issues are in them: they show in a column only issues name once the list is saved. Null where
/// none are.
fn removedNote(a: Allocator, read: t.Issues, rows: []const t.WorkflowColumn) ?[]const u8 {
    var removed: std.ArrayList([]const u8) = .empty;
    var count: u32 = 0;
    for (configured(read), 0..) |state, place| {
        const kept = for (rows) |row| {
            if (core.optionalEql(row.was, state) or eql(forms.trimmed(row.name), state)) break true;
        } else false;
        if (kept) continue;
        var in_it: u32 = 0;
        for (read.issues) |issue| {
            const workflow = issue.workflow orelse continue;
            if (issue.state == .open and workflow == place) in_it += 1;
        }
        if (in_it == 0) continue;
        count += in_it;
        must(removed.append(a, state));
    }
    if (count == 0) return null;
    return texts.removedStates(a, count, removed.items);
}
