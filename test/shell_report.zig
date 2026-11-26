//! Which of the machine's views the macOS shell draws and which of its actions it sends, read
//! from the shell's Swift source (test/swift_tokens.zig). `zig build shell-report` prints it
//! (test/shell_report_main.zig); it fails no build and no test, whatever it finds.
//!
//! - A view is drawn where the shell names `GD_VIEW_<view>`, or reads the kind of its model,
//!   `gd_model_as_<Model>`: a sheet drawn by the kind of its model draws every view of that kind.
//! - An action is sent where the shell names `GD_ACTION_<action>` or `gd_send_<action>`, the
//!   action's name as C writes it.
//!
//! Each view and action it does not draw or send is printed with the todo of `todos` that covers
//! it, or as one with none.

const std = @import("std");
const tokens = @import("swift_tokens.zig");
const Allocator = std.mem.Allocator;

pub const View = struct {
    name: []const u8,
    /// The name of the type of its model, without its namespace: `ConfirmModel`.
    model: []const u8,
};

/// A view or an action, by its name in the machine, and the issue of `git issue` that covers it.
pub const Todo = struct {
    name: []const u8,
    issue: []const u8,
};

/// What the shell names: the views, the kinds of models and the actions, as C writes them.
pub const Shell = struct {
    views: std.StringHashMapUnmanaged(void) = .empty,
    models: std.StringHashMapUnmanaged(void) = .empty,
    actions: std.StringHashMapUnmanaged(void) = .empty,

    /// Adds what the Swift `source` names.
    pub fn scan(shell: *Shell, a: Allocator, source: []const u8) tokens.Error!void {
        for (try tokens.tokenize(a, source, 1)) |token| {
            if (token.kind != .identifier) continue;
            const prefixes = [_]struct { []const u8, *std.StringHashMapUnmanaged(void) }{
                .{ "GD_VIEW_", &shell.views },
                .{ "gd_model_as_", &shell.models },
                .{ "GD_ACTION_", &shell.actions },
                .{ "gd_send_", &shell.actions },
            };
            for (prefixes) |p| if (std.mem.startsWith(u8, token.text, p[0])) {
                try p[1].put(a, token.text[p[0].len..], {});
            };
        }
    }

    pub fn draws(shell: Shell, view: View) bool {
        return shell.views.contains(view.name) or shell.models.contains(view.model);
    }

    pub fn sends(shell: Shell, a: Allocator, action: []const u8) Allocator.Error!bool {
        return shell.actions.contains(try cName(a, action));
    }
};

/// `name` as C writes it: `_` for each character that can't be part of an identifier.
pub fn cName(a: Allocator, name: []const u8) Allocator.Error![]const u8 {
    const out = try a.dupe(u8, name);
    for (out) |*ch| if (!std.ascii.isAlphanumeric(ch.*) and ch.* != '_') {
        ch.* = '_';
    };
    return out;
}

/// Writes the report on `views` and `actions` of the machine, as `shell` draws and sends them.
pub fn write(
    a: Allocator,
    w: *std.Io.Writer,
    shell: Shell,
    views: []const View,
    actions: []const []const u8,
    todos: []const Todo,
) !void {
    var undrawn: std.ArrayList([]const u8) = .empty;
    for (views) |v| if (!shell.draws(v)) try undrawn.append(a, v.name);
    var unsent: std.ArrayList([]const u8) = .empty;
    for (actions) |name| if (!try shell.sends(a, name)) try unsent.append(a, name);

    try w.print("The macOS shell draws {d} of {d} views, and sends {d} of {d} actions.\n", .{
        views.len - undrawn.items.len, views.len, actions.len - unsent.items.len, actions.len,
    });
    try list(w, "Views it does not draw", undrawn.items, todos);
    try list(w, "Actions no control or key of it sends", unsent.items, todos);
}

fn list(w: *std.Io.Writer, title: []const u8, names: []const []const u8, todos: []const Todo) !void {
    if (names.len == 0) return;
    try w.print("{s}:\n", .{title});
    for (names) |name| {
        if (todoOf(todos, name)) |issue| {
            try w.print("  {s}: todo {s}\n", .{ name, issue });
        } else {
            try w.print("  {s}: no todo\n", .{name});
        }
    }
}

fn todoOf(todos: []const Todo, name: []const u8) ?[]const u8 {
    for (todos) |t| if (std.mem.eql(u8, t.name, name)) return t.issue;
    return null;
}

// ---- tests ----

const testing = std.testing;

fn reportOf(source: []const u8, views: []const View, actions: []const []const u8, todos: []const Todo) ![]const u8 {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var shell: Shell = .{};
    try shell.scan(a, source);
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    errdefer out.deinit();
    try write(a, &out.writer, shell, views, actions, todos);
    return out.toOwnedSlice();
}

test "a view is drawn where the shell names it or reads the kind of its model" {
    const views = [_]View{
        .{ .name = "Home", .model = "HomeModel" },
        .{ .name = "AskDialog", .model = "ConfirmModel" },
        .{ .name = "DropDialog", .model = "ConfirmModel" },
        .{ .name = "Menu", .model = "ViewModel" },
        .{ .name = "Other", .model = "ViewModel" },
    };
    const source =
        \\switch shown.view {
        \\case GD_VIEW_Home: draw()
        \\}
        \\if gd_model_as_ConfirmModel(top) != nil { confirm() }
        \\// GD_VIEW_Menu, in a comment
        \\let s = "GD_VIEW_Other"
    ;
    const got = try reportOf(source, &views, &.{}, &.{.{ .name = "Menu", .issue = "8efff4e" }});
    defer testing.allocator.free(got);
    try testing.expectEqualStrings(
        \\The macOS shell draws 3 of 5 views, and sends 0 of 0 actions.
        \\Views it does not draw:
        \\  Menu: todo 8efff4e
        \\  Other: no todo
        \\
    , got);
}

test "an action is sent where the shell names it as C writes it" {
    const actions = [_][]const u8{ "app.quit", "branch.publish", "help.open", "diff.close" };
    const source =
        \\button.action = { core.send(GD_ACTION_app_quit) }
        \\_ = gd_send_help_open(core, window, revision)
        \\let x = GD_ACTION_diff_closed
    ;
    const got = try reportOf(source, &.{}, &actions, &.{.{ .name = "branch.publish", .issue = "69c1637" }});
    defer testing.allocator.free(got);
    try testing.expectEqualStrings(
        \\The macOS shell draws 0 of 0 views, and sends 2 of 4 actions.
        \\Actions no control or key of it sends:
        \\  branch.publish: todo 69c1637
        \\  diff.close: no todo
        \\
    , got);
}
