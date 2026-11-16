//! The app's words with values in them, which the app core formats and a view
//! model carries: a shell shows them as they are and substitutes nothing.
//! The words that never change are the machine's `texts` (src/texts.zig).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const M = core.M;
const t = core.t;
const must = uim.must;

/// The title of the commit button: amending the last commit, or committing
/// the `included` files to `branch`.
pub fn commitButton(a: Allocator, amending: bool, included: usize, branch: []const u8) []const u8 {
    if (amending) return "Amend last commit";
    if (included == 0) return must(a.print("Commit to {s}", .{branch}));
    return must(a.print("Commit {d} {s} to {s}", .{ included, if (included == 1) "file" else "files", branch }));
}

/// Which branch the changes are on.
pub fn branchLabel(a: Allocator, branch: []const u8) []const u8 {
    return must(a.print("Branch: {s}", .{branch}));
}

/// The commit just made, by its summary.
pub fn lastCommit(a: Allocator, summary: []const u8) []const u8 {
    return must(a.print("Committed: {s}", .{summary}));
}

/// The item of a changed file's menu that ignores every file of its
/// `extension`, which holds its dot.
pub fn ignoreExtension(a: Allocator, extension: []const u8) []const u8 {
    return must(a.print("Ignore All *{s} Files (Add to .gitignore)", .{extension}));
}

/// What the banner of `operation` says: what is left to do, with the
/// number of `conflicts`, and what waits for it.
pub fn banner(a: Allocator, operation: t.Operation, conflicts: u32) []const u8 {
    const files = if (conflicts == 1) "file" else "files";
    const waits = switch (operation) {
        .merge => "the merge",
        .rebase => "the rebase",
        .cherryPick => "the cherry-pick",
        .revert => "the revert",
        .conflictsLeft => {
            if (conflicts == 0) return "No conflicted files are left";
            return must(a.print("{d} conflicted {s} left", .{ conflicts, files }));
        },
    };
    if (conflicts == 0) return must(a.print("All conflicts are resolved: continue {s}", .{waits}));
    return must(a.print("Resolve {d} conflicted {s} to continue {s}", .{ conflicts, files, waits }));
}

/// What a notice says: that a request of `op` failed, and why if `cause`
/// says it. The text is allocated in `a`.
pub fn notice(a: Allocator, op: M.Operation, cause: []const u8) []const u8 {
    const what = switch (op) {
        .@"Op.LoadDiff" => "Couldn't load the diff",
        .@"Op.RefreshStatus" => "Couldn't read the changes",
        .@"Op.LoadHistory" => "Couldn't load the history",
        .@"Op.LoadCompare" => "Couldn't compare the branches",
        .@"Op.Fetch" => "Couldn't fetch",
        else => "Something went wrong",
    };
    if (cause.len == 0) return must(a.dupe(u8, what));
    return must(a.print("{s}: {s}", .{ what, cause }));
}

/// Whether a shell fails an effect with `err` because of the platform, which
/// `shellFailure` words.
pub fn byPlatform(err: M.Error) bool {
    return switch (err) {
        .@"Shell.Unsupported", .@"Path.Missing", .@"Shell.Refused" => true,
        else => false,
    };
}

/// Why the effect `request` asked for failed with `err`, one that
/// `byPlatform` names: what couldn't be done and why, then what the
/// platform said, if `said` is not empty. The text is allocated in `a`.
pub fn shellFailure(a: Allocator, err: M.Error, request: M.Request, said: []const u8) []const u8 {
    const why = switch (err) {
        .@"Shell.Unsupported" => "GitDesk can't do this here.",
        .@"Path.Missing" => "it is not there any more.",
        .@"Shell.Refused" => "the system didn't do it.",
        else => unreachable,
    };
    const what = switch (request) {
        .@"External.Open" => |open| switch (open) {
            .editor => |path| must(a.print("open {s} in an editor", .{path})),
            .terminal => |path| must(a.print("open {s} in a terminal", .{path})),
            .fileManager => |path| must(a.print("show {s}", .{path})),
            .defaultProgram => |path| must(a.print("open {s}", .{path})),
            .chooser => |path| must(a.print("open {s} with another program", .{path})),
            .help => "open the help",
            .gitConfig => "open git's config file",
        },
        .@"Clipboard.Copy" => "copy to the clipboard",
        .@"Notifications.RequestPermission" => "ask to show notifications",
        .@"Updates.Check" => "check for updates",
        .@"CLI.Install" => "install the command-line tool",
        else => "do this",
    };
    if (said.len == 0) return must(a.print("Couldn't {s}: {s}", .{ what, why }));
    return must(a.print("Couldn't {s}: {s} {s}", .{ what, why, said }));
}

/// What a call of `op` is doing while it waits for `effect`, null while it
/// waits for a call of its subject: the `doing` of its entry in the event's
/// `running`, which a shell shows while the machine waits for it.
pub fn doing(op: M.Operation, effect: ?M.Effect) []const u8 {
    const waits_for = effect orelse return "Waiting for another operation\u{2026}";
    // The status read after the commands of an operation that changes the repository.
    if (waits_for == .@"Git.Status") switch (op) {
        .@"Op.LoadAppState",
        .@"Op.AddLocalRepository",
        .@"Op.CreateRepository",
        .@"Op.CloneRepository",
        .@"Op.SwitchRepository",
        .@"Op.LoadDiff",
        .@"Op.LoadHistory",
        .@"Op.LoadCompare",
        => {},
        else => return "Reading the changes\u{2026}",
    };
    return switch (op) {
        .@"Op.Commit" => "Committing\u{2026}",
        .@"Op.AmendCommit" => "Amending the last commit\u{2026}",
        .@"Op.UndoCommit" => "Undoing the last commit\u{2026}",
        .@"Op.CompleteWelcome" => "Saving your name and email\u{2026}",
        .@"Op.LoadAppState" => "Starting\u{2026}",
        .@"Op.AddLocalRepository" => "Adding the repository\u{2026}",
        .@"Op.CreateRepository" => "Creating the repository\u{2026}",
        .@"Op.CloneRepository" => "Cloning\u{2026}",
        .@"Op.SwitchRepository" => "Opening the repository\u{2026}",
        .@"Op.RefreshStatus" => "Reading the changes\u{2026}",
        .@"Op.LoadDiff" => "Loading the diff\u{2026}",
        .@"Op.Fetch" => "Fetching\u{2026}",
        .@"Op.Pull" => "Pulling\u{2026}",
        .@"Op.Push", .@"Op.ForcePush" => "Pushing\u{2026}",
        .@"Op.PublishBranch" => "Publishing the branch\u{2026}",
        .@"Op.CheckoutBranch", .@"Op.StashAndCheckout" => "Switching branches\u{2026}",
        .@"Op.Merge" => "Merging\u{2026}",
        .@"Op.Rebase" => "Rebasing\u{2026}",
        .@"Op.CherryPick" => "Cherry-picking\u{2026}",
        .@"Op.StashAll" => "Stashing the changes\u{2026}",
        .@"Op.DiscardChanges" => "Discarding the changes\u{2026}",
        else => "Working\u{2026}",
    };
}

test "the commit button says what a click commits" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Amend last commit", commitButton(a, true, 2, "main"));
    try std.testing.expectEqualStrings("Commit to main", commitButton(a, false, 0, "main"));
    try std.testing.expectEqualStrings("Commit 1 file to main", commitButton(a, false, 1, "main"));
    try std.testing.expectEqualStrings("Commit 3 files to main", commitButton(a, false, 3, "main"));
}

test "a notice says what failed in the app's words, and why if it is known" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Couldn't load the diff: unreadable", notice(a, .@"Op.LoadDiff", "unreadable"));
    try std.testing.expectEqualStrings("Couldn't fetch", notice(a, .@"Op.Fetch", ""));
    try std.testing.expectEqualStrings("Something went wrong: no", notice(a, .@"Op.SetCommitOption", "no"));
}

test "a failure of the platform says what couldn't be done, why, and what the platform said" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    const shown: M.Request = .{ .@"External.Open" = .{ .fileManager = "/r/demo/notes.txt" } };
    try expectEqualStrings(
        "Couldn't show /r/demo/notes.txt: it is not there any more.",
        shellFailure(a, .@"Path.Missing", shown, ""),
    );
    const copy: M.Request = .{ .@"Clipboard.Copy" = .{ .text = "main" } };
    try expectEqualStrings(
        "Couldn't copy to the clipboard: the system didn't do it. The pasteboard is locked.",
        shellFailure(a, .@"Shell.Refused", copy, "The pasteboard is locked."),
    );
    const help: M.Request = .{ .@"External.Open" = .{ .help = .logs } };
    try expectEqualStrings(
        "Couldn't open the help: GitDesk can't do this here.",
        shellFailure(a, .@"Shell.Unsupported", help, ""),
    );
}

test "what a call is doing is its operation's, its status read's, or the wait for its subject" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Committing\u{2026}", doing(.@"Op.Commit", .@"Git.Add"));
    try expectEqualStrings("Reading the changes\u{2026}", doing(.@"Op.Commit", .@"Git.Status"));
    try expectEqualStrings("Starting\u{2026}", doing(.@"Op.LoadAppState", .@"Git.Status"));
    try expectEqualStrings("Waiting for another operation\u{2026}", doing(.@"Op.Fetch", null));
}

test "the labels of the changes view" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Branch: main", branchLabel(a, "main"));
    try std.testing.expectEqualStrings("Committed: Fix it", lastCommit(a, "Fix it"));
    try std.testing.expectEqualStrings("Ignore All *.txt Files (Add to .gitignore)", ignoreExtension(a, ".txt"));
}

test "a banner names what waits and counts the conflicted files" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Resolve 2 conflicted files to continue the merge", banner(a, .merge, 2));
    try expectEqualStrings("Resolve 1 conflicted file to continue the cherry-pick", banner(a, .cherryPick, 1));
    try expectEqualStrings("All conflicts are resolved: continue the rebase", banner(a, .rebase, 0));
    try expectEqualStrings("1 conflicted file left", banner(a, .conflictsLeft, 1));
}
