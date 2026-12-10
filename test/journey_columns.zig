//! Journeys: the dialog Edit Columns, which edits the workflow states the settings name, a column
//! each of the board: renamed in place, added, removed and moved, refused in the executor's words,
//! and written to the work tree's `.gitissuez` with the issues of a state renamed
//! (docs/decisions.md). Not offered where git's config sets them.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectEqualDeep = std.testing.expectEqualDeep;
const gitdesk_texts = journey.M.texts;

const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794839400, .offset = 60 };

/// The issues of the board: two in ready, one in review, one in a state only it names, one open
/// that names none, in the backlog, and one done.
const example: t.Issues = .{
    .issues = &.{
        issue("c1000000-0000-4000-8000-000000000001", .open, 1),
        issue("c2000000-0000-4000-8000-000000000002", .open, 1),
        issue("c3000000-0000-4000-8000-000000000003", .open, 3),
        issue("c4000000-0000-4000-8000-000000000004", .open, 4),
        issue("c5000000-0000-4000-8000-000000000005", .open, null),
        issue("c6000000-0000-4000-8000-000000000006", .closed, null),
    },
    .workflowStates = &.{ "backlog", "ready", "in-progress", "review", "legacy" },
    .configuredStates = 4,
    .workflowSource = .file,
};

/// An issue of `id`, by Ada, in `state` and the workflow state at `workflow`.
fn issue(comptime id: []const u8, state: t.IssueState, workflow: ?u32) t.Issue {
    return .{ .id = id, .shortId = id[0..7], .title = id[0..2], .state = state, .workflow = workflow, .author = ada };
}

/// A session whose window shows the issues of `read` as a board, with Edit Columns open.
fn opened(read: t.Issues) !*Journey {
    const j = try Journey.start(.{ .issues = read });
    errdefer j.destroy();
    j.send(.@"area.select", .{ .area = .issues });
    try j.readHeadFiles(&.{});
    j.send(.@"issues.layout", .{ .issuesLayout = .board });
    j.send(.@"issues.columns.open", {});
    try j.expectStack(&.{ .IssuesView, .EditColumnsDialog });
    return j;
}

fn dialog(j: *Journey) !t.EditColumnsModel {
    return j.modelOf(.EditColumnsDialog);
}

/// The names of the rows of the dialog, in their order.
fn names(j: *Journey) ![]const []const u8 {
    const rows = (try dialog(j)).columns;
    const out = try j.arena.allocator().alloc([]const u8, rows.len);
    for (out, rows) |*name, row| name.* = row.name;
    return out;
}

fn expectNames(j: *Journey, expected: []const []const u8) !void {
    try expectEqualDeep(expected, try names(j));
}

/// The rows of the form as they are, with the row at `at` named `name`: what a shell sends as a
/// row is edited in place.
fn renamed(j: *Journey, at: usize, name: []const u8) ![]const t.WorkflowColumn {
    const rows = (try j.form(.EditColumnsDialog)).fields.columns.?;
    const out = try j.arena.allocator().dupe(t.WorkflowColumn, rows);
    out[at].name = name;
    return out;
}

fn rename(j: *Journey, at: usize, name: []const u8) !void {
    j.edit(.{ .EditColumnsDialog = .{ .columns = try renamed(j, at, name) } });
}

/// The request Save made.
fn written(j: *Journey) !t.WorkflowStatesEdit {
    return (try j.request(.@"Op.EditWorkflowStates")).request.@"Op.EditWorkflowStates";
}

/// The refusal's words, as the executor says them.
fn words(j: *Journey, refusal: t.WorkflowRefusal) ![]const u8 {
    return refusal.text(j.arena.allocator());
}

test "Edit Columns opens with the states the settings name; a state added is written last" {
    const j = try opened(example);
    defer j.destroy();
    const model = try dialog(j);
    try expectEqualStrings(gitdesk_texts.edit_columns, model.title);
    try expectEqualStrings(gitdesk_texts.save_columns, model.primary);
    // Those the settings name, not the one only an issue names.
    try expectNames(j, &.{ "backlog", "ready", "in-progress", "review" });
    try expect(model.removes);
    try expectEqual(null, model.note);
    // As it opened, it saves nothing: quiet, with nothing to show.
    var form = try j.form(.EditColumnsDialog);
    try expect(!form.valid());
    try expectEqual(null, form.errors.columns);
    try expect(!try j.can(.@"dialog.submit"));

    // + adds a state, last, named as no row is.
    j.send(.@"issues.columns.add", {});
    j.send(.@"issues.columns.add", {});
    try expectNames(j, &.{ "backlog", "ready", "in-progress", "review", "new-state", "new-state-2" });
    form = try j.form(.EditColumnsDialog);
    try expect(form.valid());
    try expectEqual(null, form.fields.columns.?[4].was);
    // Named in place, and the second removed.
    try rename(j, 4, " qa ");
    j.send(.@"issues.columns.remove", .{ .column = 5 });
    try expectNames(j, &.{ "backlog", "ready", "in-progress", "review", " qa " });

    j.send(.@"dialog.submit", {});
    const request = try written(j);
    const states: []const []const u8 = &.{ "backlog", "ready", "in-progress", "review", "qa" };
    try expectEqualDeep(states, request.states);
    try expectEqual(0, request.renames.len);
    try expectEqualStrings("Saving the columns\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.EditWorkflowStates", .{ .@"Git.EditWorkflowStates" = {} });
    // `.gitissuez` is a file of the working tree: the status that lists it is read, and the
    // window takes it.
    const after = j.status(.{ .changes = &.{.{ .path = ".gitissuez", .kind = .untracked }} });
    try j.answer(.@"Op.EditWorkflowStates", .{ .@"Git.Status" = after });
    try expectEqual(after.version, j.app.status.get().?.version);
    // The issues are read again, and the dialog closes.
    try expectEqualStrings("Reading the issues\u{2026}", (try j.busy()).?);
    var read = example;
    read.workflowStates = &.{ "backlog", "ready", "in-progress", "review", "qa", "legacy" };
    read.configuredStates = 5;
    try j.answer(.@"Op.EditWorkflowStates", .{ .@"Git.Issues" = read });
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{.IssuesView});
    const columns = (try j.modelOf(.IssuesView)).columns;
    try expectEqual(7, columns.len);
    try expectEqualStrings("qa", columns[4].name);
    try expect(columns[4].takesCards and !columns[5].takesCards);
}

test "a state renamed moves its issues with it, and two swapped move each other's" {
    const j = try opened(example);
    defer j.destroy();
    try rename(j, 1, "doing");
    try expect((try j.form(.EditColumnsDialog)).valid());
    // A state renamed is no state removed: its issues go with it.
    try expectEqual(null, (try dialog(j)).note);
    try rename(j, 0, "review");
    try rename(j, 3, "backlog");
    j.send(.@"dialog.submit", {});
    const request = try written(j);
    try expectEqualDeep(@as([]const []const u8, &.{ "review", "doing", "in-progress", "backlog" }), request.states);
    try expectEqualDeep(@as([]const t.WorkflowRename, &.{
        .{ .from = "backlog", .to = "review" },
        .{ .from = "ready", .to = "doing" },
        .{ .from = "review", .to = "backlog" },
    }), request.renames);
}

test "a row moved up, down or dropped goes before the row it lands on, and a move where it is does nothing" {
    const j = try opened(example);
    defer j.destroy();
    // Move Up: before the row above it; Move Down: before the one after the next.
    j.send(.@"issues.columns.move", .{ .column = 3, .beforeColumn = 2 });
    try expectNames(j, &.{ "backlog", "ready", "review", "in-progress" });
    j.send(.@"issues.columns.move", .{ .column = 0, .beforeColumn = 2 });
    try expectNames(j, &.{ "ready", "backlog", "review", "in-progress" });
    // Dropped last, and dropped first.
    j.send(.@"issues.columns.move", .{ .column = 0 });
    try expectNames(j, &.{ "backlog", "review", "in-progress", "ready" });
    j.send(.@"issues.columns.move", .{ .column = 2, .beforeColumn = 0 });
    try expectNames(j, &.{ "in-progress", "backlog", "review", "ready" });
    // Where it is, or past the rows: nothing, and nothing said.
    j.send(.@"issues.columns.move", .{ .column = 1, .beforeColumn = 1 });
    j.send(.@"issues.columns.move", .{ .column = 1, .beforeColumn = 2 });
    j.send(.@"issues.columns.move", .{ .column = 3 });
    j.send(.@"issues.columns.move", .{ .column = 4, .beforeColumn = 0 });
    j.send(.@"issues.columns.move", .{ .column = 0, .beforeColumn = 5 });
    try expectNames(j, &.{ "in-progress", "backlog", "review", "ready" });
    try expectEqual(null, (try dialog(j)).notice);
    // Back as they opened: nothing to save.
    j.send(.@"issues.columns.move", .{ .column = 0, .beforeColumn = 3 });
    try expectNames(j, &.{ "backlog", "review", "in-progress", "ready" });
    j.send(.@"issues.columns.move", .{ .column = 3, .beforeColumn = 1 });
    j.send(.@"issues.columns.move", .{ .column = 3, .beforeColumn = 2 });
    try expectNames(j, &.{ "backlog", "ready", "in-progress", "review" });
    try expect(!try j.can(.@"dialog.submit"));
    j.send(.@"issues.columns.move", .{ .column = 3, .beforeColumn = 0 });
    j.send(.@"dialog.submit", {});
    const request = try written(j);
    try expectEqualDeep(@as([]const []const u8, &.{ "review", "backlog", "ready", "in-progress" }), request.states);
    try expectEqual(0, request.renames.len);
}

test "a state removed whose issues are open says where they show then; the last row stays" {
    const j = try opened(example);
    defer j.destroy();
    j.send(.@"issues.columns.remove", .{ .column = 1 });
    try expectNames(j, &.{ "backlog", "in-progress", "review" });
    try expectEqualStrings(
        "2 issues are in ready, which Save removes: they show in a column of their own then, which takes no card.",
        (try dialog(j)).note.?,
    );
    j.send(.@"issues.columns.remove", .{ .column = 2 });
    try expectEqualStrings(
        "3 issues are in ready and review, which Save removes: they show in a column of their own then, " ++
            "which takes no card.",
        (try dialog(j)).note.?,
    );
    // A row named as the state removed keeps it: its issues stay in it.
    j.send(.@"issues.columns.add", {});
    try rename(j, 2, "review");
    try expectEqualStrings(
        "2 issues are in ready, which Save removes: they show in a column of their own then, which takes no card.",
        (try dialog(j)).note.?,
    );
    // The backlog's issue names none: it goes to the first state the list names.
    j.send(.@"issues.columns.remove", .{ .column = 0 });
    try expectNames(j, &.{ "in-progress", "review" });
    j.send(.@"issues.columns.remove", .{ .column = 0 });
    try expectNames(j, &.{"review"});
    try expect(!(try dialog(j)).removes);
    // The list names one state at least.
    j.send(.@"issues.columns.remove", .{ .column = 0 });
    j.send(.@"issues.columns.remove", .{ .column = 1 });
    try expectNames(j, &.{"review"});
    j.send(.@"dialog.submit", {});
    const request = try written(j);
    try expectEqualDeep(@as([]const []const u8, &.{"review"}), request.states);
    try expectEqual(0, request.renames.len);
}

test "a name refused shows on its row in the executor's words, and keeps Save from being offered" {
    const j = try opened(example);
    defer j.destroy();
    try rename(j, 1, "Bad Name");
    var form = try j.form(.EditColumnsDialog);
    try expect(!form.valid());
    const bad = try words(j, .{ .reason = .invalid, .name = "Bad Name" });
    try expectEqualStrings(
        "Bad Name is not a workflow state: states are lowercase letters, digits and '-', a letter first",
        bad,
    );
    try expectEqualStrings(bad, form.errors.columns.?);
    var rows = (try dialog(j)).columns;
    try expectEqualStrings(bad, rows[1].refused.?);
    try expectEqual(null, rows[0].refused);
    try expect(!try j.can(.@"dialog.submit"));
    // Two of one name: the second says so; an empty name, that it has none.
    try rename(j, 1, "review");
    try rename(j, 0, "");
    form = try j.form(.EditColumnsDialog);
    rows = (try dialog(j)).columns;
    try expectEqualStrings(try words(j, .{ .reason = .unnamed }), rows[0].refused.?);
    try expectEqual(null, rows[1].refused);
    try expectEqualStrings(try words(j, .{ .reason = .repeated, .name = "review" }), rows[3].refused.?);
    // The form says the first row's.
    try expectEqualStrings(rows[0].refused.?, form.errors.columns.?);
    // A submit sent all the same is refused by the form, and nothing is written.
    j.send(.@"dialog.submit", {});
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{ .IssuesView, .EditColumnsDialog });
    try rename(j, 0, "backlog");
    try rename(j, 1, "ready");
    try expect(!(try j.form(.EditColumnsDialog)).valid());
    try expectEqual(null, (try j.form(.EditColumnsDialog)).errors.columns);
}

test "Edit Columns is not offered where git's config sets the workflow states" {
    var read = example;
    read.workflowSource = .gitConfig;
    const j = try Journey.start(.{ .issues = read });
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .issues });
    try expect(!try j.can(.@"issues.columns.open"));
    const withheld = (try j.withheld(.@"issues.columns.open")).?;
    try expectEqualStrings(
        "git's config sets issue.workflowStates, which overrides .gitissuez: edit the columns there",
        withheld.why,
    );
}

test "Cancel writes nothing, and the dialog opens again with the states as they are" {
    const j = try opened(example);
    defer j.destroy();
    try rename(j, 1, "doing");
    j.send(.@"issues.columns.add", {});
    j.send(.@"dialog.cancel", {});
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{.IssuesView});
    j.send(.@"issues.columns.open", {});
    try expectNames(j, &.{ "backlog", "ready", "in-progress", "review" });
}

test "a write that fails reads the status and the issues again and says why" {
    const j = try opened(example);
    defer j.destroy();
    j.send(.@"issues.columns.add", {});
    j.send(.@"dialog.submit", {});
    const refusal = try words(j, .{ .reason = .overridden });
    // The write may have written the file before it failed: the status is read all the same.
    try j.failWith(
        .@"Op.EditWorkflowStates",
        .{ .name = .@"Issue.WorkflowStatesOverridden", .cause = refusal },
        j.status(.{}),
    );
    var read = example;
    read.workflowSource = .gitConfig;
    try j.answer(.@"Op.EditWorkflowStates", .{ .@"Git.Issues" = read });
    try expectEqual(0, j.unresolved());
    // The dialog stays under the error, with what it holds, as New Issue does.
    try j.expectStack(&.{ .IssuesView, .EditColumnsDialog, .ErrorDialog });
    try expectEqualStrings(refusal, (try j.modelOf(.ErrorDialog)).message);
}
