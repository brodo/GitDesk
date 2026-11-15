//! The app's words with values in them, which the app core formats and a view
//! model carries: a shell shows them as they are and substitutes nothing.
//! The words that never change are the machine's `texts` (src/texts.zig).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const M = core.M;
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
}
