//! The words of what waits: the banner of an operation that stopped, and the
//! conflicts dialog with its rows.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const t = core.t;
const must = uim.must;
const Always = uim.Always;
const plural = @import("words.zig").plural;
const operationWords = @import("words.zig").operationWords;

/// What the banner of `operation` says: what is left to do, with the
/// number of `conflicts`, and what waits for it. A rebase stopped at an
/// `edit` step, `editing`, waits for the commit to be changed.
pub fn banner(a: Allocator, operation: t.Operation, conflicts: u32, editing: bool) []const u8 {
    const files = if (conflicts == 1) "file" else "files";
    if (editing and conflicts == 0) return edit_stop;
    const waits = (operationWords(operation) orelse {
        if (conflicts == 0) return "No conflicted files are left";
        return must(a.print("{d} conflicted {s} left", .{ conflicts, files }));
    }).object;
    if (conflicts == 0) return must(a.print("All conflicts are resolved: continue {s}", .{waits}));
    return must(a.print("Resolve {d} conflicted {s} to continue {s}", .{ conflicts, files, waits }));
}

/// The banner of a rebase stopped at an `edit` step
/// (docs/adr/index.md#0168,
/// docs/adr/index.md#0185).
const edit_stop = "The rebase stopped so that you can change a commit. " ++
    "Commit or discard your changes to tracked files, then continue.";

/// The banner of a `git am` or a rebase that applies patches, `operation`, stopped at a patch that
/// is not applied, named by its `subject` where it is known: for a rebase, the commit picked
/// (docs/adr/index.md#0177,
/// docs/adr/index.md#0181).
pub fn patchNotApplied(a: Allocator, operation: ?t.Operation, subject: ?[]const u8) []const u8 {
    const rebase = operation == .rebase;
    const what = if (rebase) "commit" else "patch";
    const or_abort = if (rebase) "abort the rebase" else "abort applying patches";
    const said = subject orelse return must(a.print("The current {s} is not applied: skip it, or {s}", .{
        what, or_abort,
    }));
    return must(a.print("The {s} \u{201c}{s}\u{201d} is not applied: skip it, or {s}", .{ what, said, or_abort }));
}

/// What the conflicts dialog says under its rows while a file is conflicted.
const resolve_elsewhere = "Resolve the files with your tool of choice, or close this dialog to resolve them later.";

/// How the conflicts dialog names a side of an operation: by `name` in the choices of a row,
/// "Use the modified file from main", and with `where` before the name in what the conflict is,
/// "deleted on main".
const SideName = struct { where: []const u8, name: []const u8 };

/// The model of the conflicts dialog of the status `s`: the operation that waits on its branch,
/// the files still conflicted and those resolved, and its words. At a patch a `git am` or a
/// rebase that applies patches stopped at that is not applied, it says so, has no rows, and skips
/// in place of continuing; a rebase's patch is a commit, applied to the base
/// (docs/adr/index.md#0177,
/// docs/adr/index.md#0181).
pub fn conflictsDialog(a: Allocator, s: t.Status) t.ConflictsModel {
    // HEAD on no branch is named by what it is, as no branch.
    const branch = if (s.tip == .detached) "the detached HEAD" else s.branch;
    if (s.patchNotApplied) return if (s.operation == .rebase) .{
        .conflicts = &.{},
        .title = "Commit Not Applied",
        .summary = notAppliedSummary(a, s.patch, "commit", "the base"),
        .abortButton = abortOf(.rebase),
        .skipButton = "Skip Commit",
    } else .{
        .conflicts = &.{},
        .title = "Patch Not Applied",
        .summary = notAppliedSummary(a, s.patch, "patch", branch),
        .abortButton = abortOf(.am),
        .skipButton = "Skip Patch",
    };
    const operation = s.operation;
    const resolved = s.resolved;
    const left = s.unresolved();
    const by_hand = s.conflicts.len - left;
    const current: SideName = .{ .where = "on", .name = branch };
    // A side is named by a branch where GitHub Desktop names one, and by GitDesk's words where
    // git keeps none
    // (docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md).
    const merged: SideName = if (s.mergedBranch) |name|
        .{ .where = "on", .name = name }
    else
        .{ .where = "on", .name = "the merged branch" };
    const rebased: SideName = if (s.rebasedBranch) |name|
        .{ .where = "on", .name = name }
    else
        .{ .where = "in", .name = "the commit applied" };
    // Nothing is said of resolving where no file was conflicted: at an `edit` step, and at a pick
    // that brings nothing
    // (docs/adr/index.md#0188).
    const summary: ?[]const u8 = if (left > 0)
        must(a.print("{d} conflicted {s}", .{ left, plural(left, "file", "files") }))
    else if (by_hand + resolved.len > 0)
        "All conflicted files have been resolved"
    else
        null;
    const waiting = operation orelse .conflictsLeft;
    const head: SideName, const incoming: SideName = switch (waiting) {
        .merge => .{ current, merged },
        // A rebase replays the commits of the branch on the base: HEAD is the base, and the
        // commit applied is of the branch rebased.
        .rebase => .{ .{ .where = "on", .name = "the base" }, rebased },
        .cherryPick => .{ current, .{ .where = "in", .name = "the picked commit" } },
        .revert => .{ current, .{ .where = "by", .name = "the revert" } },
        // A patch is applied to the current branch, as a picked commit is.
        .am => .{ current, .{ .where = "in", .name = "the patch" } },
        .conflictsLeft => .{ current, .{ .where = "in", .name = "the incoming changes" } },
    };
    // GitHub Desktop's title, "Resolve conflicts before Merge" (docs/decisions.md), and the buttons
    // in title case; nothing waits to be continued or aborted where the conflicts are a command's
    // that is over: they are resolved, or left as they are
    // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
    const title: []const u8, const abort: ?[]const u8, const go_on: ?[]const u8 = switch (waiting) {
        inline else => |op| if (comptime operationWords(op)) |named| .{
            "Resolve conflicts before " ++ named.title,
            abortOf(op),
            "Continue " ++ named.title,
        } else .{ "Resolve conflicts", null, null },
    };
    const rows = must(a.alloc(t.ConflictedFile, left));
    // The files resolved, under the conflicted ones: first those resolved by hand, which git
    // holds conflicted still and the continue adds, with no undo, as GitHub Desktop draws them;
    // then those git holds resolved, whose undo makes the conflict again
    // (docs/adr/index.md#0173, docs/decisions.md).
    const done = must(a.alloc(t.ResolvedFile, by_hand + resolved.len));
    var at_row: usize = 0;
    var at_done: usize = 0;
    for (s.conflicts) |c| {
        const file: t.Path = .{ .path = c.path };
        if (c.resolvedByHand()) {
            done[at_done] = .{
                .path = c.path,
                .folder = file.folder(),
                .name = file.name(),
                .resolution = no_conflicts_remaining,
                .undo = false,
            };
            at_done += 1;
            continue;
        }
        const both_deleted = c.head == .deleted and c.incoming == .deleted;
        rows[at_row] = .{
            .path = c.path,
            .folder = file.folder(),
            .name = file.name(),
            .conflict = conflictOf(a, c, head, incoming),
            .marked = if (c.marked) |n| markedOf(a, n) else null,
            .useHead = if (both_deleted) "Delete the file" else useSide(a, c.head, head),
            .useIncoming = if (both_deleted) null else useSide(a, c.incoming, incoming),
        };
        at_row += 1;
    }
    Always.at(.a_row_for_each_conflict, at_row == rows.len and at_done == by_hand);
    for (done[at_done..], resolved) |*row, path| {
        const file: t.Path = .{ .path = path };
        row.* = .{ .path = path, .folder = file.folder(), .name = file.name(), .resolution = "Resolved" };
    }
    return .{
        .conflicts = rows,
        .resolved = done,
        .title = title,
        .summary = summary,
        .elsewhere = if (left > 0) resolve_elsewhere else null,
        .abortButton = abort,
        .continueButton = go_on,
    };
}

/// The button that aborts `operation`, which waits: the title of the confirmation it opens too.
fn abortOf(comptime operation: t.Operation) []const u8 {
    return "Abort " ++ comptime operationWords(operation).?.title;
}

/// What the conflicts dialog says of a patch that is not applied, `what` it is, named by its
/// `subject` where it is known, on `branch`.
fn notAppliedSummary(a: Allocator, subject: ?[]const u8, what: []const u8, branch: []const u8) []const u8 {
    const patch = if (subject) |said|
        must(a.print("\u{201c}{s}\u{201d}", .{said}))
    else
        must(a.print("the current {s}", .{what}));
    return must(a.print(
        "None of the changes of {s} are in {s}: they don't apply to its files, " ++
            "or each conflict was resolved to {s}'s side.",
        .{ patch, branch, branch },
    ));
}

/// What each side did to the conflicted file `c`, the sides named `head` and `incoming`:
/// "Modified on main, deleted on the merged branch", "Added on main and on the merged branch".
fn conflictOf(a: Allocator, c: t.Conflict, head: SideName, incoming: SideName) []const u8 {
    const did: []const u8 = switch (c.head) {
        .modified => "Modified",
        .added => "Added",
        .deleted => "Deleted",
    };
    if (c.head == c.incoming) return must(a.print("{s} {s} {s} and {s} {s}", .{
        did, head.where, head.name, incoming.where, incoming.name,
    }));
    const it_did: []const u8 = switch (c.incoming) {
        .modified => "modified",
        .added => "added",
        .deleted => "deleted",
    };
    return must(a.print("{s} {s} {s}, {s} {s} {s}", .{
        did, head.where, head.name, it_did, incoming.where, incoming.name,
    }));
}

/// How many conflicts, `n`, the markers of a conflicted file mark, in GitHub Desktop's words
/// (docs/decisions.md).
fn markedOf(a: Allocator, n: u32) []const u8 {
    Always.at(.markers_mark_some_conflicts, n != 0);
    return must(a.print("{d} {s}", .{ n, plural(n, "conflict", "conflicts") }));
}

/// What a file resolved by hand is, its markers all gone, in GitHub Desktop's words.
const no_conflicts_remaining = "No conflicts remaining";

/// The choice that takes the side named `side`, which did `change` to the file.
fn useSide(a: Allocator, change: t.SideChange, side: SideName) []const u8 {
    return switch (change) {
        .modified => must(a.print("Use the modified file from {s}", .{side.name})),
        .added => must(a.print("Use the added file from {s}", .{side.name})),
        .deleted => must(a.print("Delete the file, as {s} did", .{side.name})),
    };
}

test "the conflicts dialog's buttons and its own titles are in title case, and so are the form dialogs'" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectTitleCase = @import("words.zig").expectTitleCase;
    for (std.enums.values(t.Operation)) |operation| {
        for ([_]bool{ false, true }) |not_applied| {
            const model = conflictsDialog(a, .{
                .version = 1,
                .branch = "main",
                .defaultBranch = "main",
                .branches = &.{"main"},
                .published = &.{},
                .remote = false,
                .ahead = 0,
                .behind = 0,
                .unpushedTags = 0,
                .changes = &.{},
                .stash = false,
                .operation = operation,
                .patchNotApplied = not_applied and (operation == .am or operation == .rebase),
                .conflicts = &.{},
                .resolved = &.{},
                .commits = &.{},
                .totalCommits = 0,
            });
            // GitHub Desktop's title of an operation that waits stays as it has it (docs/decisions.md).
            if (!std.mem.startsWith(u8, model.title, "Resolve conflicts")) try expectTitleCase(model.title);
            if (model.abortButton) |button| try expectTitleCase(button);
            if (model.continueButton) |button| try expectTitleCase(button);
            if (model.skipButton) |button| try expectTitleCase(button);
        }
    }
    const form_dialogs = @import("form_dialogs.zig");
    try expectTitleCase(form_dialogs.start_rebase);
    try expectTitleCase(form_dialogs.cherry_pick_title);
    try expectTitleCase(form_dialogs.cherry_pick_button);
}

test "a banner names what waits and counts the conflicted files" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Resolve 2 conflicted files to continue the merge", banner(a, .merge, 2, false));
    try expectEqualStrings("Resolve 1 conflicted file to continue the cherry-pick", banner(a, .cherryPick, 1, false));
    try expectEqualStrings("All conflicts are resolved: continue the rebase", banner(a, .rebase, 0, false));
    try expectEqualStrings("1 conflicted file left", banner(a, .conflictsLeft, 1, false));
    try expectEqualStrings("Resolve 1 conflicted file to continue applying patches", banner(a, .am, 1, false));
    try expectEqualStrings("All conflicts are resolved: continue applying patches", banner(a, .am, 0, false));
    try expectEqualStrings(
        "The rebase stopped so that you can change a commit. " ++
            "Commit or discard your changes to tracked files, then continue.",
        banner(a, .rebase, 0, true),
    );
    try expectEqualStrings(
        "The patch \u{201c}Change a on topic\u{201d} is not applied: skip it, or abort applying patches",
        patchNotApplied(a, .am, "Change a on topic"),
    );
    try expectEqualStrings(
        "The current patch is not applied: skip it, or abort applying patches",
        patchNotApplied(a, .am, null),
    );
    try expectEqualStrings(
        "The commit \u{201c}Make a executable\u{201d} is not applied: skip it, or abort the rebase",
        patchNotApplied(a, .rebase, "Make a executable"),
    );
    try expectEqualStrings(
        "The current commit is not applied: skip it, or abort the rebase",
        patchNotApplied(a, .rebase, null),
    );
}

test "the conflicts dialog of a patch that is not applied says so, has no rows, and skips in place of continuing" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    var s: t.Status = .{
        .version = 1,
        .branch = "main",
        .defaultBranch = "main",
        .branches = &.{"main"},
        .published = &.{},
        .remote = false,
        .ahead = 0,
        .behind = 0,
        .unpushedTags = 0,
        .changes = &.{},
        .stash = false,
        .operation = .am,
        .patchNotApplied = true,
        .patch = "Change a on topic",
        .conflicts = &.{},
        .resolved = &.{"a.txt"},
        .commits = &.{},
        .totalCommits = 0,
    };
    const model = conflictsDialog(a, s);
    try expectEqualStrings("Patch Not Applied", model.title);
    try expectEqualStrings(
        "None of the changes of \u{201c}Change a on topic\u{201d} are in main: they don't apply to its files, " ++
            "or each conflict was resolved to main's side.",
        model.summary.?,
    );
    try std.testing.expectEqual(0, model.conflicts.len);
    try std.testing.expectEqual(0, model.resolved.len);
    try expectEqualStrings("Skip Patch", model.skipButton.?);
    try expectEqualStrings("Abort Applying Patches", model.abortButton.?);
    try std.testing.expectEqual(null, model.continueButton);
    s.patch = null;
    try expectEqualStrings(
        "None of the changes of the current patch are in main: they don't apply to its files, " ++
            "or each conflict was resolved to main's side.",
        conflictsDialog(a, s).summary.?,
    );
    // A `git am` with a conflict continues, and skips nothing.
    s.patchNotApplied = false;
    s.conflicts = &.{.{ .path = "a.txt", .head = .modified, .incoming = .modified }};
    const conflicted = conflictsDialog(a, s);
    try expectEqualStrings("Continue Applying Patches", conflicted.continueButton.?);
    try std.testing.expectEqual(null, conflicted.skipButton);
    // On no branch, HEAD's side is named as no branch.
    s.tip = .detached;
    s.branch = "";
    const detached = conflictsDialog(a, s).conflicts[0];
    try expectEqualStrings("Use the modified file from the detached HEAD", detached.useHead);
}

test "a conflicted row counts the conflicts its markers mark, and one with none left is resolved" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    const expectEqual = std.testing.expectEqual;
    var s: t.Status = .{
        .version = 1,
        .branch = "main",
        .defaultBranch = "main",
        .branches = &.{"main"},
        .published = &.{},
        .remote = false,
        .ahead = 0,
        .behind = 0,
        .unpushedTags = 0,
        .changes = &.{},
        .stash = false,
        .operation = .merge,
        .conflicts = &.{
            .{ .path = "one.txt", .head = .modified, .incoming = .modified, .marked = 1 },
            .{ .path = "three.txt", .head = .added, .incoming = .added, .marked = 3 },
            .{ .path = "done.txt", .head = .modified, .incoming = .modified, .marked = 0 },
            .{ .path = "picture.png", .head = .modified, .incoming = .modified },
            .{ .path = "gone.txt", .head = .modified, .incoming = .deleted },
        },
        .resolved = &.{"taken.txt"},
        .commits = &.{},
        .totalCommits = 0,
    };
    var model = conflictsDialog(a, s);
    try expectEqual(4, model.conflicts.len);
    try expectEqualStrings("1 conflict", model.conflicts[0].marked.?);
    try expectEqualStrings("3 conflicts", model.conflicts[1].marked.?);
    // A binary file and one a side deleted have no markers to count: they are conflicted still.
    try expectEqualStrings("picture.png", model.conflicts[2].path);
    try expectEqual(null, model.conflicts[2].marked);
    try expectEqual(null, model.conflicts[3].marked);
    try expectEqualStrings("4 conflicted files", model.summary.?);
    // The file with no marker left is resolved, as GitHub Desktop draws it: first of the resolved
    // rows, with no undo; the one git holds resolved has one.
    try expectEqual(2, model.resolved.len);
    try expectEqualStrings("done.txt", model.resolved[0].path);
    try expectEqualStrings("No conflicts remaining", model.resolved[0].resolution);
    try expectEqual(false, model.resolved[0].undo);
    try expectEqualStrings("taken.txt", model.resolved[1].path);
    try expectEqual(true, model.resolved[1].undo);
    try expectEqual(4, s.unresolved());
    // Each resolved by hand or by git: the dialog says all are, and continues.
    s.conflicts = &.{.{ .path = "done.txt", .head = .modified, .incoming = .modified, .marked = 0 }};
    model = conflictsDialog(a, s);
    try expectEqual(0, model.conflicts.len);
    try expectEqualStrings("All conflicted files have been resolved", model.summary.?);
    try expectEqual(null, model.elsewhere);
    try expectEqualStrings("Continue Merge", model.continueButton.?);
    try expectEqual(0, s.unresolved());
    s.resolved = &.{};
    try expectEqualStrings("All conflicted files have been resolved", conflictsDialog(a, s).summary.?);
}

test "the conflicts dialog speaks of resolving only where a file was conflicted" {
    // docs/adr/index.md#0188
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    const expectEqual = std.testing.expectEqual;
    var s: t.Status = .{
        .version = 1,
        .branch = "main",
        .defaultBranch = "main",
        .branches = &.{"main"},
        .published = &.{},
        .remote = false,
        .ahead = 0,
        .behind = 0,
        .unpushedTags = 0,
        .changes = &.{},
        .stash = false,
        .operation = .cherryPick,
        .conflicts = &.{.{ .path = "a.txt", .head = .modified, .incoming = .modified }},
        .resolved = &.{"b.txt"},
        .commits = &.{},
        .totalCommits = 0,
    };
    // A file conflicted: the count, and the line on resolving elsewhere.
    var model = conflictsDialog(a, s);
    try expectEqualStrings("1 conflicted file", model.summary.?);
    try expectEqualStrings(resolve_elsewhere, model.elsewhere.?);
    // Every file resolved: the summary says so, and the line goes.
    s.conflicts = &.{};
    model = conflictsDialog(a, s);
    try expectEqualStrings("All conflicted files have been resolved", model.summary.?);
    try expectEqual(null, model.elsewhere);
    // A pick that brings nothing, where no file was conflicted: neither, and the title stays.
    s.resolved = &.{};
    model = conflictsDialog(a, s);
    try expectEqual(null, model.summary);
    try expectEqual(null, model.elsewhere);
    try expectEqualStrings("Resolve conflicts before Cherry-pick", model.title);
    // An `edit` step of a rebase: the same.
    s.operation = .rebase;
    s.editing = true;
    model = conflictsDialog(a, s);
    try expectEqual(null, model.summary);
    try expectEqual(null, model.elsewhere);
    try expectEqualStrings("Resolve conflicts before Rebase", model.title);
}

test "the conflicts dialog of a rebase stopped at a commit not applied names the commit and the base" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    var s: t.Status = .{
        .version = 1,
        .tip = .detached,
        .branch = "",
        .defaultBranch = "main",
        .branches = &.{ "main", "topic" },
        .published = &.{},
        .remote = false,
        .ahead = 0,
        .behind = 0,
        .unpushedTags = 0,
        .changes = &.{},
        .stash = false,
        .operation = .rebase,
        .patchNotApplied = true,
        .patch = "Make a executable",
        .conflicts = &.{},
        .commits = &.{},
        .totalCommits = 0,
    };
    const model = conflictsDialog(a, s);
    try expectEqualStrings("Commit Not Applied", model.title);
    try expectEqualStrings(
        "None of the changes of \u{201c}Make a executable\u{201d} are in the base: they don't apply to its " ++
            "files, or each conflict was resolved to the base's side.",
        model.summary.?,
    );
    try std.testing.expectEqual(0, model.conflicts.len);
    try expectEqualStrings("Skip Commit", model.skipButton.?);
    try expectEqualStrings("Abort Rebase", model.abortButton.?);
    try std.testing.expectEqual(null, model.continueButton);
    s.patch = null;
    try expectEqualStrings(
        "None of the changes of the current commit are in the base: they don't apply to its files, " ++
            "or each conflict was resolved to the base's side.",
        conflictsDialog(a, s).summary.?,
    );
}
