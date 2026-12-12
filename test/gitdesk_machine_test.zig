//! GitDesk's machine (src/machine.zig) compiles, its tables line up with its
//! enums, and the C header of its ABI compiles and agrees with the Zig side.

const std = @import("std");
const uim = @import("uim");
const m = uim.machine;
const gitdesk = @import("gitdesk_machine");
const g = gitdesk.M;
const types = gitdesk.types;
const invariants = @import("gitdesk_invariants.zig");
/// gitdesk.h, as a C compiler reads it.
const h = @import("gitdesk_h");

const Name = @TypeOf(gitdesk.machine.conditions[0].name);

/// The conditions of the `when` of an action that name no reasons, each with why its action needs
/// none: its control is not drawn dimmed while it fails, as an item a context menu leaves out, a
/// button the view hides or a gesture; or what fails is in sight, as nothing selected; or it
/// fails only where no control of it is shown. Every other condition of an action's `when` names
/// its reasons, which the dimmed control's help says
/// (docs/adr/0230-the-ui-machine-and-its-format.md).
const needs_no_reason = [_]struct { Name, []const u8 }{
    .{ .actsOnLocalBranch, "fails over a remote's branch's menu, which leaves the item out" },
    .{ .amending, "Cancel Amend is hidden while no amend is under way" },
    .{ .branchIsNotDefault, "Update from {default} names the default branch it is dimmed on" },
    .{ .branchNotPinned, "the menu of a branch has Unpin in the place of Pin" },
    .{ .branchPinned, "the menu of a branch has Pin in the place of Unpin" },
    .{ .canAbort, "the conflicts dialog hides Abort where nothing waits" },
    .{ .canSearchHistory, "the search field is dimmed over a comparison and while commits are moved" },
    .{ .canFinishGitFlowBranch, "Branch › Git-Flow dims Finish Branch…; a branch's menu leaves it out" },
    .{ .canSetUpGitFlow, "Branch › Git-Flow has Edit Git-Flow… beside it, which a repository set up offers" },
    .{ .canStartGitFlowBranch, "Branch › Git-Flow has Set Up Git-Flow… above it while none is set up" },
    .{ .canUndoCommit, "Undo is hidden while there is nothing to undo" },
    .{ .changesShow, "the list shows that there are no changes, or that the filter hides them" },
    .{ .commitReorderable, "the menu of a commit leaves the item out" },
    .{ .comparing, "the comparison's tabs and Clear are hidden while nothing is compared" },
    .{ .createsKnown, "its button is shown only for a folder GitDesk knows" },
    .{ .customToolSelected, "the sheet Custom Tools dims − while its list selects no tool" },
    .{ .diffCanExpand, "no diff is shown, or it shows the whole file already" },
    .{ .diffExpandedWhole, "no diff is shown, or it shows no expanded lines" },
    .{ .diffOfOneCommitShown, "a gesture on the gutter, which has no control" },
    .{ .diffSelectable, "a gesture on the gutter, which has no control" },
    .{ .diffShown, "no diff is shown" },
    .{ .diffTextSelected, "no text is selected" },
    .{ .diffTextShown, "no diff is shown" },
    .{ .dragsCommits, "a gesture on a commit's row, which has no control" },
    .{ .failedInGit, "the error dialog hides Open in Terminal" },
    .{ .fileForDiffTool, "a file's menu leaves the item out while the settings name no diff tool" },
    .{ .fileStashable, "a menu's own, or of the changed file selected, beside Stash All Changes, which says why" },
    .{ .filterHidesEveryFile, "Clear Filter is hidden while the filter hides nothing" },
    .{ .filterOptionOn, "the popover's Clear is hidden while no option is on" },
    .{ .hasChanges, "the changes list shows that there are none" },
    .{ .hasPath, "a menu's own, or of the file selected, where nothing selected is in sight" },
    .{ .hasRepositories, "the blank slate says there are none" },
    .{ .hasSha, "a menu's own, which no view but the menu holds" },
    .{ .historyHasMore, "loaded by scrolling, with no control" },
    .{ .descriptionShown, "a measure the shell reports, with no control" },
    .{ .descriptionToggles, "the button shows only while it is offered" },
    .{ .imagesCompared, "the tabs over the images show only while two are compared" },
    .{ .issuesShown, "View's Show Issues in Sidebar is unchecked above it, and a message links no issue then" },
    .{ .linesOfWorkingTree, "the gutter's menu leaves the item out" },
    .{ .moving, "keys of the history while commits are moved, with no control" },
    .{ .notMoving, "a gesture on a commit's row, which has no control" },
    .{ .nothingWaits, "the menu of an entry of the reflog leaves Reset out while something waits" },
    .{ .openRepositoryHasAlias, "Remove Alias is dimmed on a repository without an alias" },
    .{ .milestonesShown, "a row of the sidebar, which lists no milestone while View hides them" },
    .{ .mergeToolChosen, "the conflicts dialog hides the button while the settings name no merge tool" },
    .{ .operationInProgress, "View Conflicts… is dimmed while nothing waits" },
    .{ .patchNotApplied, "the conflicts dialog hides Skip where no patch waits" },
    .{ .pathHasExtension, "the menu of a changed file leaves the item out; the menu bar's says there is none" },
    .{ .placeCanGoDown, "a key of the history while commits are moved, with no control" },
    .{ .placeCanGoUp, "a key of the history while commits are moved, with no control" },
    .{ .remoteDiverged, "the remote's menu leaves Force Push out" },
    .{ .repositoryOpen, "fails only in the list of repositories over the blank slate, a menu" },
    .{ .reviewHasPicks, "the review's Delete is dimmed while no branch is picked" },
    .{ .selectedNotCheckedOut, "Check Out names the branch, which is checked out already" },
    .{ .shellChoosesProgram, "the shell can't choose a program: no control of it is drawn" },
    .{ .shipsCommandLineTool, "a shell ships the tool in its bundle: only a run outside one has none" },
    .{ .showsFileHistory, "Show All Commits shows only over the history of a file" },
    .{ .showsAuthorHistory, "Show Everyone's Commits shows only over one person's commits" },
    .{ .showsFilesAtCommit, "Show Current Files shows only over the files of a commit" },
    .{ .statusUnread, "the error dialog hides Read Again" },
    .{ .submoduleInitialized, "the menu of a submodule leaves Open in New Window out" },
    .{ .templateSelected, "the settings' − is dimmed while the list selects no template" },
    .{ .gitFlowSetUp, "Branch › Git-Flow has Set Up Git-Flow… above it while none is set up" },
    .{ .groupSelected, "the settings' − is dimmed while the list selects no group" },
    .{ .worktreeNotOpen, "the menu of a worktree leaves the item out" },
    .{ .worktreeRemovable, "the menu of a worktree leaves the item out" },
};

fn namedByWhen(comptime name: Name) bool {
    const d = gitdesk.machine;
    for (d.views) |v| for (v.actions) |a| if (a.when) |w| if (w == name) return true;
    for (d.global) |a| if (a.when) |w| if (w == name) return true;
    for (d.app) |a| if (a.when) |w| if (w == name) return true;
    return false;
}

fn needsNoReason(comptime name: Name) bool {
    for (needs_no_reason) |entry| if (entry[0] == name) return true;
    return false;
}

test "every condition of an action's when names its reasons, or says why it needs none" {
    const problems = comptime blk: {
        @setEvalBranchQuota(1_000_000);
        var out: []const u8 = "";
        for (gitdesk.machine.conditions) |c| {
            if (!namedByWhen(c.name)) continue;
            if (c.why == null and !needsNoReason(c.name))
                out = out ++ @tagName(c.name) ++ " names no reasons and is not in `needs_no_reason`\n";
            if (c.why != null and needsNoReason(c.name))
                out = out ++ @tagName(c.name) ++ " names reasons and is in `needs_no_reason`\n";
        }
        for (needs_no_reason) |entry| if (!namedByWhen(entry[0])) {
            out = out ++ @tagName(entry[0]) ++ " is in `needs_no_reason`, but no action's when names it\n";
        };
        break :blk out;
    };
    try std.testing.expectEqualStrings("", problems);
}

test "enums and tables have the same order" {
    const mach = g.machine;
    inline for (.{
        .{ g.View, mach.views },
        .{ g.Route, mach.routes },
        .{ g.Operation, mach.operations },
        .{ g.Task, mach.tasks },
    }) |pair| {
        const names = @typeInfo(pair[0]).@"enum".field_names;
        try std.testing.expectEqual(names.len, pair[1].len);
        inline for (names, 0..) |name, i| try std.testing.expectEqualStrings(name, pair[1][i].name);
    }
    // What a view accepts is its own actions, the global ones and the app's it doesn't replace:
    // every view takes the one that closes its window, and the app's that quits.
    for (mach.views) |v| {
        var own: usize = 0;
        var closes = false;
        var quits = false;
        for (v.accepts) |a| {
            closes = closes or a.def.do == .close;
            quits = quits or a.def.action == @backingInt(g.Action.@"app.quit");
            if (a.source != null) own += 1;
        }
        try std.testing.expect(closes and quits);
        try std.testing.expectEqual(v.actions.len, own);
    }
    // The app's quit is the action that quits, and every quit saves the windows first.
    try std.testing.expectEqual(g.Action.@"app.quit", g.quit_action.?);
    try std.testing.expectEqual(g.Operation.@"Op.SaveWindows", g.at_quit.?);
}

test "start is the app-state load, in no window, and a window of a repository opens its repository" {
    const start = g.machine.start;
    try std.testing.expect(start == .operation);
    try std.testing.expectEqual(g.Operation.@"Op.LoadAppState", @as(g.Operation, @fromBackingInt(start.operation)));
    const repository = g.machine.windows[@backingInt(g.WindowKind.Repository)].start;
    try std.testing.expectEqual(g.Operation.@"Op.OpenWindow", @as(g.Operation, @fromBackingInt(repository.operation)));
    try std.testing.expectEqual(4, @typeInfo(g.WindowKind).@"enum".field_names.len);
}

test "every target index is in range" {
    const mach = g.machine;
    for (mach.views) |v| for (v.actions) |a| try checkTarget(a.do);
    for (mach.routes) |r| {
        for (r.cases) |do| try checkTarget(do);
        try checkTarget(r.otherwise);
    }
    for (mach.operations) |op| {
        try checkTarget(op.then);
        for (op.errors) |e| try checkTarget(e.target);
    }
}

fn checkTarget(t: m.Target) !void {
    const mach = g.machine;
    switch (t) {
        .view => |i| try std.testing.expect(i < mach.views.len),
        .route => |i| try std.testing.expect(i < mach.routes.len),
        .operation => |i| try std.testing.expect(i < mach.operations.len),
        .replace => |inner| try checkTarget(inner.*),
        .open, .open_each, .reopen, .reopen_with => |k| try std.testing.expect(k < mach.windows.len),
        .open_at, .open_with => |o| {
            try std.testing.expect(o.kind < mach.windows.len);
            try checkTarget(o.target.*);
        },
        .over => |x| {
            try std.testing.expect(x.view < mach.views.len);
            try checkTarget(x.target.*);
        },
        .cancel_of => |x| {
            try std.testing.expect(x.operation < mach.operations.len);
            try checkTarget(x.target.*);
        },
        .back, .home, .stay, .quit, .close => {},
    }
}

test "the header declares every struct as Zig lays it out" {
    @setEvalBranchQuota(1_000_000);
    var structs: usize = 0;
    inline for (comptime std.meta.declarations(types)) |name| {
        // types.zig also holds constants of the data, such as `page_size`.
        if (@TypeOf(@field(types, name)) != type) continue;
        const T = @field(types, name);
        if (@typeInfo(T) != .@"struct") continue;
        // The header leaves out what no value of the ABI uses, such as the state.
        if (!@hasDecl(h, "gd_" ++ name)) continue;
        const declared = uim.cabi.Held(T);
        const in_c = @field(h, "gd_" ++ name);
        try std.testing.expectEqual(@sizeOf(declared), @sizeOf(in_c));
        inline for (@typeInfo(declared).@"struct".field_names) |field|
            try std.testing.expectEqual(@offsetOf(declared, field), @offsetOf(in_c, field));
        structs += 1;
    }
    try std.testing.expect(structs > 90);
    inline for (uim.abi.function_names) |name| try std.testing.expect(@hasDecl(h, "gd_" ++ name));
    // An int keeps its width, and the names of the ids are there for logging.
    try std.testing.expectEqual(u32, @FieldType(h.gd_LineRange, "from"));
    try std.testing.expectEqualStrings("ChangesView", std.mem.span(h.gd_view_name(h.GD_VIEW_ChangesView)));
    try std.testing.expectEqualStrings("AutoFetch", std.mem.span(h.gd_task_name(h.GD_TASK_AutoFetch)));
    // A typed function per action, field of a form, and value of an event or an effect.
    inline for (.{
        "gd_send_dialog_submit",             "gd_send_changes_file_select",      "gd_send_diff_expand",
        "gd_edit_CommitMessageForm_summary", "gd_form_CommitMessageForm",        "gd_shown_ChangesView",
        "gd_effect_Clipboard_Copy",          "gd_effect_subject",                "gd_items_diffLines",
        "gd_resolve_Clipboard_Copy",         "gd_resolve_Git_Compare",           "gd_effect_name",
        "gd_notify_status",                  "gd_send_repository_remove_submit", "gd_send_reorder_drop",
        "gd_settings",
    }) |name| try std.testing.expect(@hasDecl(h, name));
    // One send per action, and the settings named by the ABI, not by their Zig type.
    inline for (.{
        "gd_send_dialog_submit_RemoveRepositoryChoice", "gd_send_commit_drag_CommitDrag", "gd_CoreSettings",
    }) |name| try std.testing.expect(!@hasDecl(h, name));
}

test "the header numbers views, operations, actions, forms, notification kinds, lists and sources as the machine does" {
    try std.testing.expectEqual(@backingInt(g.View.ChangesView), h.GD_VIEW_ChangesView);
    try std.testing.expectEqual(@backingInt(g.Operation.@"Op.Commit"), h.GD_OP_Op_Commit);
    // An action's constant is its name with `_` for each `.`.
    @setEvalBranchQuota(100_000);
    inline for (@typeInfo(g.Action).@"enum".field_names) |name| {
        comptime var c_name: [name.len]u8 = name[0..name.len].*;
        comptime std.mem.replaceScalar(u8, &c_name, '.', '_');
        try std.testing.expectEqual(@backingInt(@field(g.Action, name)), @field(h, "GD_ACTION_" ++ c_name));
    }
    inline for (@typeInfo(g.Form).@"enum".field_names) |name|
        try std.testing.expectEqual(@backingInt(@field(g.Form, name)), @field(h, "GD_FORM_" ++ name));
    inline for (@typeInfo(g.NotificationKind).@"enum".field_names) |name| try std.testing.expectEqual(
        @backingInt(@field(g.NotificationKind, name)),
        @field(h, "GD_NOTIFICATION_" ++ name),
    );
    inline for (@typeInfo(g.List).@"enum".field_names) |name|
        try std.testing.expectEqual(@backingInt(@field(g.List, name)), @field(h, "GD_LIST_" ++ name));
    // A source's constant is its name with `_` for each `.`, and a kind it posts carries nothing.
    inline for (@typeInfo(g.Source).@"enum".field_names) |name| {
        comptime var c_name: [name.len]u8 = name[0..name.len].*;
        comptime std.mem.replaceScalar(u8, &c_name, '.', '_');
        try std.testing.expectEqual(@backingInt(@field(g.Source, name)), @field(h, "GD_SOURCE_" ++ c_name));
    }
    try std.testing.expect(@hasDecl(h, "gd_post_minute") and @hasDecl(h, "gd_post_task_ReadChanges"));
}

test "the header has the app's texts and the text of each diff area" {
    @setEvalBranchQuota(100_000);
    inline for (@typeInfo(gitdesk.texts).@"struct".decl_names) |name|
        try std.testing.expectEqualStrings(@field(g.texts, name), @field(h, "GD_TEXT_" ++ name));
    try std.testing.expectEqualStrings("Add Local Repository\u{2026}", h.GD_TEXT_add_local_repository_ellipsis);
    // The diff area is a union, whose text takes its tag.
    const Area = std.meta.Tag(types.DiffArea);
    inline for (@typeInfo(Area).@"enum".field_names) |case| {
        const area = @field(Area, case);
        const tag = @field(h, "GD_DiffArea_" ++ case);
        try std.testing.expectEqualStrings(types.DiffArea.text(area), std.mem.span(h.gd_DiffArea_text(tag)));
    }
    try std.testing.expectEqualStrings("", std.mem.span(h.gd_DiffArea_text(h.GD_DiffArea_lines)));
    try std.testing.expectEqual(null, h.gd_DiffArea_text(99));
}

test "every effect has the types of its executor, every operation lists effects, and every type compiles" {
    const effects = @typeInfo(g.Effect).@"enum".field_names;
    inline for (.{ g.Request, g.Result, g.Progress }) |U|
        try std.testing.expectEqual(effects.len, @typeInfo(U).@"union".field_names.len);
    const ops = @typeInfo(g.Operation).@"enum".field_names;
    try std.testing.expectEqual(ops.len, @typeInfo(g.OpRequest).@"union".field_names.len);
    // A commit turns its prompt off if its confirmation says so, and asks for the effects of its
    // git commands, the closes of the issues its message closes, the status after them, the
    // comparison shown, the issues, and what a move of HEAD changed.
    try std.testing.expectEqualSlices(
        []const u8,
        &.{
            "State.PromptOff", "Git.ResetIndex", "Git.Add",    "Git.Apply",
            "Git.Commit",      "Git.EditIssue",  "Git.Status", "Git.Compare",
            "Git.Issues",      "Git.Log",        "Git.Reflog", "Git.Files",
            "Git.FileContent", "Git.Blame",
        },
        comptime uim.compile.tagNames(g.EffectOf(.@"Op.Commit")),
    );
    try std.testing.expectEqual(types.CommitMessage, @FieldType(g.Next(.@"Op.Commit"), "Git.Commit"));
    try std.testing.expectEqual(types.Status, @FieldType(@FieldType(g.Last(.@"Op.Commit"), "Git.Status"), "result"));
    // One error carries data, the git too old the start found (ADR 0162); of a failed step, the app
    // core reads the status it left.
    try std.testing.expectEqual(1, @typeInfo(g.DataError).@"enum".field_names.len);
    try std.testing.expectEqual(types.GitVersion, g.DataOf(.@"Git.TooOld"));
    inline for (@typeInfo(types).@"struct".decl_names) |name| {
        if (@TypeOf(@field(types, name)) == type) _ = @sizeOf(@field(types, name));
    }
    inline for (.{
        g.Context, g.Payload, g.ViewParams, g.ViewModel,    g.OpParams, g.Request,
        g.Result,  g.Subject, g.Fields,     g.Notification, g.Item,
    }) |T| _ = @sizeOf(T);
    // Every request names the repository it acts on, except the calls the app core does itself.
    try std.testing.expectEqual(types.Subject, g.Subject);
    var with_subject: usize = 0;
    for (g.machine.operations) |op| with_subject += @intFromBool(op.subject);
    try std.testing.expectEqual(119, with_subject);
    _ = g.actionConstants(.global, 0);
}

test "every value the machine describes has a C type, and the header declares it" {
    @setEvalBranchQuota(100_000);
    inline for (.{
        g.ViewParams, g.ViewModel, g.Request, g.Result, g.Progress, g.Fields, g.Notification, g.Item,
    }) |U| inline for (@typeInfo(U).@"union".field_types) |Case| try expectCType(Case);
    try expectCType(g.Subject);
}

/// `Case`, the type of a value that crosses the C ABI, has a C type, and the header declares it.
fn expectCType(comptime Case: type) !void {
    if (Case == void) return;
    _ = @sizeOf(uim.cabi.Held(Case));
    if (@typeInfo(Case) == .@"struct" and @typeInfo(Case).@"struct".field_names.len != 0) {
        const short = comptime blk: {
            const name = @typeName(Case);
            break :blk name[std.mem.lastIndexOfScalar(u8, name, '.').? + 1 ..];
        };
        try std.testing.expect(@hasDecl(h, "gd_" ++ short));
    }
}

/// Answers every projection with zeroes, as an empty model would.
const Zeroes = struct {
    pub fn answer(_: Zeroes, comptime p: g.Projection, _: g.ArgumentOf(p)) g.AnswerOf(p) {
        return std.mem.zeroes(g.AnswerOf(p));
    }
};

/// Gives every action what an empty model would: nothing selected.
const Blanks = struct {
    pub fn of(_: Blanks, comptime view: ?g.View, comptime action: g.Action) g.GivenOf(view, action) {
        return uim.typed.blank(g.GivenOf(view, action));
    }
};

/// A window whose live state is all zero.
const ZeroWindow = struct {
    of: *const g.WindowState,

    pub fn state(w: ZeroWindow) *const g.WindowState {
        return w.of;
    }
};

test "every condition compiles on the machine's types and runs on an empty state" {
    @setEvalBranchQuota(1_000_000);
    const state = std.mem.zeroes(types.State);
    const window_state: g.WindowState = .{ .Repository = std.mem.zeroes(types.WindowState) };
    const window: ?ZeroWindow = .{ .of = &window_state };
    const c = g.conditions;
    const mach = g.machine;
    const err: ?g.ErrorInfo = .{ .name = .@"Git.Failed", .cause = "" };
    // Each view on top, with its own params, all zero.
    var held: usize = 0;
    inline for (@typeInfo(g.View).@"enum".field_names, 0..) |name, i| {
        const at: g.View = @field(g.View, name);
        const params = @unionInit(g.ViewParams, name, std.mem.zeroes(@FieldType(g.ViewParams, name)));
        const cx = .{
            .state = &state,
            .view = @as(?g.View, at),
            .params = params,
            .@"error" = err,
            .answers = Zeroes{},
            .window = window,
            .given = Blanks{},
        };
        for (0..mach.views[i].actions.len) |a| held += @intFromBool(c.when(.{ .view = at }, a, cx));
        for (0..mach.global.len) |a| held += @intFromBool(c.when(.global, a, cx));
        held += @intFromBool(c.requires(at, cx));
    }
    const view: ?g.View = .ChangesView;
    for (mach.routes, 0..) |r, i| for (0..r.cases.len) |k| {
        const cx = .{
            .state = &state,
            .view = view,
            .params = g.Context{},
            .context = g.Context{},
            .payload = @as(g.Payload, .none),
            .@"error" = err,
            .answers = Zeroes{},
            .window = window,
        };
        held += @intFromBool(c.routeCase(@fromBackingInt(@intCast(i)), k, cx));
    };
    for (0..mach.tasks.len) |i| {
        const cx = .{ .state = &state, .view = view, .window = window };
        held += @intFromBool(c.taskWhen(@fromBackingInt(@intCast(i)), cx));
    }
    try std.testing.expect(held != 0);
}

test "GitDesk's invariants hold on an empty state, except where a repository's view is shown" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var problems: uim.sim.Problems = .{ .arena = arena.allocator() };
    var state = std.mem.zeroes(types.WindowState);
    try invariants.check(state, .WelcomeConfigureGit, false, &problems);
    try std.testing.expectEqual(0, problems.list.items.len);
    try invariants.check(state, .ChangesView, false, &problems);
    try std.testing.expectEqual(1, problems.list.items.len);
    try std.testing.expect(std.mem.startsWith(u8, problems.list.items[0], "RepositoryViewsNeedRepository"));
    // While a quit holds the views, the model may have moved on from what they show.
    try invariants.check(state, .ChangesView, true, &problems);
    try std.testing.expectEqual(1, problems.list.items.len);
    state.repositoryOpen = true;
    state.repo.conflicted = true;
    state.repo.branchPublished = true;
    try invariants.check(state, .ChangesView, false, &problems);
    try std.testing.expectEqual(3, problems.list.items.len);
}

/// What the simulator needs to know about GitDesk: its invariants.
const World = struct {
    app: *EmptyApp,

    /// A result with nothing in it.
    pub fn execute(_: *World, _: std.mem.Allocator, comptime effect: g.Effect, _: anytype) !g.ResultOf(effect) {
        return uim.typed.blank(g.ResultOf(effect));
    }

    pub fn check(
        _: *World,
        sim: *const uim.sim.Simulation(g).Simulator,
        shown: *const EmptyApp.R.Shown,
        problems: *uim.sim.Problems,
    ) !void {
        for (shown.windows) |w| {
            const top = w.top() orelse continue;
            const state = switch (sim.rt.stateOfWindow(w.id).*) {
                inline else => |of_kind| of_kind,
            };
            try invariants.check(state, top.view, w.closing or shown.quit != .none, problems);
        }
    }
};

// The stash requires a stash, and leads to the changes, which require the repository; the menu of
// a file of it requires a stash too. The menu of a file, of a commit, of a file of the area Files and of a diff's
// gutter requires the repository and the row it is of. The Reflog and the Issues require the
// repository and the settings that show them, and lead to the history and the changes.
test "a view that shows the repository requires it, and is left where it is gone" {
    inline for (gitdesk.machine.views) |v| {
        const view = @field(g.View, @tagName(v.name));
        if (gitdesk.conditions.showsRepository(view)) {
            const requires = v.requires orelse {
                std.debug.print("{t} shows the repository and requires nothing\n", .{view});
                return error.TestExpectedRequires;
            };
            const holds = switch (view) {
                .StashView, .StashFileContextMenu => .hasStash,
                .IssuesView => .issuesShown,
                .ChangedFileContextMenu => .changedFileListed,
                .CommittedFileContextMenu => .commitFileListed,
                .CommitContextMenu => .commitListed,
                .DiffGutterContextMenu => .gutterRowsShown,
                .ReflogView => .reflogShown,
                .TreeFileContextMenu => .treeFileListed,
                else => .repositoryOpen,
            };
            try std.testing.expectEqual(holds, requires.holds);
        }
    }
}

/// An app core whose state, requests, subjects and view models are all zero.
const EmptyApp = struct {
    const R = uim.Runtime(g);

    pub fn state(_: *const EmptyApp, _: std.mem.Allocator, _: []const R.Running) R.State {
        return std.mem.zeroes(R.State);
    }

    pub fn windowState(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime kind: g.WindowKind,
        _: g.WindowRef,
        _: []const R.Running,
    ) g.WindowStateOf(kind) {
        return std.mem.zeroes(g.WindowStateOf(kind));
    }

    /// The window of no repository, at the start.
    pub fn opens(_: *const EmptyApp, _: std.mem.Allocator, comptime kind: g.WindowKind) []const g.WindowParamsOf(kind) {
        if (comptime kind != .Repository) return &.{};
        return &.{.{}};
    }

    /// The window of no repository, after a clone, a create or an add.
    pub fn reopens(_: *const EmptyApp, _: std.mem.Allocator, comptime op: g.Operation, _: R.Call(op)) g.ReopensOf(op) {
        return .{};
    }

    pub fn project(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime p: g.Projection,
        _: ?g.WindowRef,
        _: g.ArgumentOf(p),
        _: []const R.Running,
    ) g.AnswerOf(p) {
        return std.mem.zeroes(g.AnswerOf(p));
    }

    /// Nothing is selected.
    pub fn given(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime view: ?g.View,
        comptime action: g.Action,
        _: ?g.WindowRef,
        _: g.GivenParamsOf(view),
        _: []const R.Running,
    ) g.GivenOf(view, action) {
        return uim.typed.blank(g.GivenOf(view, action));
    }

    pub fn prepare(_: *const EmptyApp, _: std.mem.Allocator, comptime op: g.Operation, _: R.Call(op)) R.Prepared(op) {
        return .{ .request = uim.typed.blank(g.OpRequestOf(op)) };
    }

    /// The first effect the operation lists, with a blank request; then done.
    pub fn step(
        _: *EmptyApp,
        _: std.mem.Allocator,
        comptime op: g.Operation,
        _: R.StepCall(op),
        last: ?g.Last(op),
    ) g.Next(op) {
        const effects = comptime uim.compile.tagNames(g.EffectOf(op));
        if (last != null or effects.len == 0) return .done;
        const Request = g.RequestOf(@field(g.Effect, effects[0]));
        return @unionInit(g.Next(op), effects[0], uim.typed.blank(Request));
    }

    pub fn subject(_: *const EmptyApp, _: std.mem.Allocator, comptime op: g.Operation, _: R.Call(op)) g.Subject {
        return std.mem.zeroes(g.Subject);
    }

    /// No source is on.
    pub fn sources(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime source: g.Source,
        _: ?g.WindowRef,
    ) g.SourceRequestsOf(source) {
        return null;
    }

    /// Every reason is worded by its name.
    pub fn whyNot(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime condition: g.Condition,
        _: g.WindowRef,
        reason: g.ReasonOf(condition),
        _: g.Action,
    ) []const u8 {
        return @tagName(reason);
    }

    pub fn viewModel(
        _: *const EmptyApp,
        _: std.mem.Allocator,
        comptime view: g.View,
        _: g.WindowRef,
        _: g.ViewParamsOf(view),
        _: g.ErrorHeld(view),
        _: []const R.Running,
    ) g.ViewModelOf(view) {
        return uim.typed.blank(g.ViewModelOf(view));
    }

    pub fn appErrorModel(_: *const EmptyApp, _: std.mem.Allocator, _: g.AppError) g.AppErrorModel {
        return uim.typed.blank(g.AppErrorModel);
    }

    pub fn validate(_: *const EmptyApp, _: std.mem.Allocator, comptime form: g.Form, _: g.WindowRef) R.Checked(form) {
        return .{ .fields = .{} };
    }

    fn zeroCase(comptime U: type, tag: std.meta.Tag(U)) U {
        switch (tag) {
            inline else => |t| return @unionInit(U, @tagName(t), uim.typed.blank(@FieldType(U, @tagName(t)))),
        }
    }
};

test "the typed runtime runs the machine: start, a result, an action, a task, a notification and a query" {
    const R = EmptyApp.R;
    var app: EmptyApp = .{};
    const rt = R.create(std.testing.allocator, R.App.of(&app));
    defer rt.destroy();
    // The machine starts with a blocking request in no window, then opens a window, which shows
    // no view while it reads its repository, and shows its first view when that ends.
    const started = rt.start().shown;
    try std.testing.expectEqual(0, started.windows.len);
    const first = (rt.takeStarted())[0];
    try std.testing.expectEqual(.@"Op.LoadAppState", first.call.op);
    try std.testing.expectEqual(.@"Git.Version", first.waitsFor().?);
    const loaded = EmptyApp.zeroCase(g.Result, first.waitsFor().?);
    const opened = (rt.resolve(first.call.id, first.step, .{ .result = loaded })).shown;
    const window = opened.windows[0].id;
    try std.testing.expectEqual(0, opened.windows[0].stack.len);
    try std.testing.expect(opened.blocking(window) != null);
    const reads = (rt.takeStarted())[0];
    try std.testing.expectEqual(.@"Op.OpenWindow", reads.call.op);
    const read = EmptyApp.zeroCase(g.Result, reads.waitsFor().?);
    const shown = (rt.resolve(reads.call.id, reads.step, .{ .result = read })).shown.window(window).?;
    try std.testing.expectEqual(shown.top().?.view, rt.top(window).?.view);
    try std.testing.expect(shown.actions.len != 0);
    for (rt.availableActions(window)) |action| try std.testing.expect(rt.isAvailable(window, action));
    _ = rt.sendAny(window, shown.actions[0], .none, shown.revision);
    _ = rt.takeStarted();
    _ = rt.refresh();
    inline for (@typeInfo(g.Task).@"enum".field_names) |name| _ = rt.startTask(window, @field(g.Task, name));
    inline for (@typeInfo(g.Notification).@"union".field_names) |name| {
        const data = std.mem.zeroes(@FieldType(g.Notification, name));
        _ = rt.notify(@unionInit(g.Notification, name, data));
    }
    inline for (@typeInfo(g.Fields).@"union".field_names) |name| {
        const fields = std.mem.zeroes(@FieldType(g.Fields, name));
        _ = rt.edit(window, @unionInit(g.Fields, name, fields), null);
    }
    var range: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer range.deinit();
    inline for (@typeInfo(g.List).@"enum".field_names) |name| {
        _ = rt.slice(range.allocator(), window, @field(g.List, name), 0, 1, null);
    }
}

/// A core of GitDesk's machine without an app behind it, for the C ABI.
const Project = struct {
    app_core: EmptyApp = .{},

    pub const machine = g;

    pub fn allocator() std.mem.Allocator {
        return std.testing.allocator;
    }

    pub fn create(gpa: std.mem.Allocator, _: std.Io, _: g.Settings) !*Project {
        const p = try gpa.create(Project);
        p.* = .{};
        return p;
    }

    pub fn destroy(p: *Project) void {
        std.testing.allocator.destroy(p);
    }

    pub fn app(p: *Project) EmptyApp.R.App {
        return .of(&p.app_core);
    }
};

/// The first effect the shell is asked to run.
const FirstEffect = struct {
    io: std.Io,
    effect_id: std.atomic.Value(u32) = .init(std.math.maxInt(u32)),
    seen: std.Io.Event = .unset,

    fn onEvent(_: ?*anyopaque, event: *const uim.abi.Event) callconv(.c) void {
        uim.abi.releaseEvent(event);
    }

    fn onEffect(ctx: ?*anyopaque, effect: *const uim.abi.Effect) callconv(.c) void {
        const first: *FirstEffect = @ptrCast(@alignCast(ctx.?));
        defer uim.abi.releaseEffect(effect);
        // Only the first is noted; the core is destroyed with the others unanswered.
        if (first.effect_id.load(.acquire) != std.math.maxInt(u32)) return;
        first.effect_id.store(effect.effect_id, .release);
        first.seen.set(first.io);
    }
};

test "the C ABI runs the machine: the shell is asked for git's version" {
    @setEvalBranchQuota(100_000);
    const C = uim.abi.Abi(Project);
    // Every function of the ABI compiles on the machine's types.
    inline for (uim.abi.function_names) |name| _ = &@field(C, name);
    var first: FirstEffect = .{ .io = std.testing.io };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const nowhere: g.Settings = .{
        .stateDir = "/nowhere",
        .git = "/nowhere/git",
        .gitEnvironment = .{},
        .started = 0,
        .utcOffset = 0,
    };
    const settings = try uim.cabi.write(arena.allocator(), nowhere);
    const core = C.create(&settings, null).?;
    defer C.destroy(core);
    _ = C.start(core, FirstEffect.onEvent, FirstEffect.onEffect, null, null, &first);
    try first.seen.waitTimeout(first.io, .{ .duration = .{ .raw = .fromSeconds(20), .clock = .awake } });
    // Without routes, every effect is the shell's: the first is the first step of loading the app's state.
    try std.testing.expectEqual(@backingInt(g.Effect.@"Git.Version"), first.effect_id.load(.acquire));
}

/// The empty app core and its world, as the simulator makes a core.
const EmptyCore = struct {
    const S = uim.sim.Simulation(g);

    gpa: std.mem.Allocator,
    app: EmptyApp = .{},
    inner: World,
    runtime: *EmptyApp.R,
    world: S.World,

    pub fn destroy(c: *EmptyCore) void {
        c.runtime.destroy();
        c.gpa.destroy(c);
    }

    const Make = struct {
        pub fn make(_: *const Make, a: std.mem.Allocator) !*EmptyCore {
            const c = try a.create(EmptyCore);
            c.* = .{ .gpa = a, .inner = undefined, .runtime = undefined, .world = undefined };
            c.inner = .{ .app = &c.app };
            c.world = .of(&c.inner);
            c.runtime = EmptyApp.R.create(a, .of(&c.app));
            return c;
        }
    };
};

test "the simulator makes values of every type of the machine" {
    @setEvalBranchQuota(1_000_000);
    if (!uim.sim.Scheduled.supported) return error.SkipZigTest;
    const mk: EmptyCore.Make = .{};
    for (0..3) |seed| {
        // An app core that does nothing may break an invariant; the session must only get that far.
        if (try EmptyCore.S.simulateScheduled(std.testing.allocator, &mk, seed, 80)) |violation| violation.deinit();
    }
}

test "the stacks a window of GitDesk can hold are within its max_depth, and one is that deep" {
    // A view left under others makes stacks of its own: more than a listing holds by default.
    const sizes: uim.stacks.Sizes = .{ .states = 1 << 18 };
    // The library lists them from the tables, every condition and every error taken every way
    // and the slot of the window followed (ADR 0240).
    try uim.stacks.expectBoundedWith(g, sizes);
    // The bound is the deepest of them: the changes with six dialogs over them, in a window of a
    // repository; the settings hold their view with the sheet Custom Tools and the error over it
    // (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md), and the about window its
    // view with the release notes or the third-party notices over it; the keyboard shortcuts their
    // view alone.
    const listed = uim.stacks.listing(g, sizes);
    const depths = [_]usize{
        listed.deepest(@backingInt(g.WindowKind.Repository)).len,
        listed.deepest(@backingInt(g.WindowKind.Settings)).len,
        listed.deepest(@backingInt(g.WindowKind.About)).len,
        listed.deepest(@backingInt(g.WindowKind.KeyboardShortcuts)).len,
    };
    try std.testing.expectEqualSlices(usize, &.{ g.max_depth, 3, 2, 1 }, &depths);
}
