//! The words of the remote's button: its title, its help, its counts and
//! the menu under it.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const M = core.M;
const t = core.t;
const must = uim.must;
const plural = @import("words.zig").plural;

/// The title of the remote's button: what a click does with the remote `remote`, named where it
/// is known, or what the call of `busy` that runs does, with the remote it talks to.
pub fn remoteButton(a: Allocator, action: t.RemoteAction, busy: ?M.Operation, remote: ?[]const u8) []const u8 {
    if (busy) |op| return switch (op) {
        .@"Op.Fetch", .@"Op.FetchRemote" => named(a, "Fetching", remote),
        .@"Op.FetchAllRemotes" => "Fetching all remotes",
        .@"Op.Pull", .@"Op.StashAndPull" => named(a, "Pulling", remote),
        .@"Op.Push", .@"Op.ForcePush" => named(a, "Pushing to", remote),
        .@"Op.PublishBranch", .@"Op.SaveRepositorySettings" => "Publishing branch",
        .@"Op.CloneRepository" => "Cloning a repository",
        else => "Working",
    };
    return switch (action) {
        .addRemote => "Add remote",
        .publish => "Publish branch",
        .push => named(a, "Push", remote),
        .pull => named(a, "Pull", remote),
        .fetch => named(a, "Fetch", remote),
    };
}

/// The help of the remote's button while a call of the remote runs, GitHub Desktop's words.
pub const hang_on = "Hang on\u{2026}";

/// What a push takes to the remote: the commits ahead of it, and the tags made in GitDesk that
/// wait for it (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
pub const Ahead = struct {
    commits: u32,
    tags: u32 = 0,
};

/// What a click on the remote's button does, as its help, with the commits and the tags it moves
/// and the remote `remote`, named where it is known: "Push 2 commits and 1 tag to origin", "Push 1
/// tag to origin", "Fetch the latest changes from origin"; "Hang on…" while a call of the remote
/// runs, whose title says which, as GitHub Desktop's button says then.
pub fn remoteHelp(
    a: Allocator,
    action: t.RemoteAction,
    busy: bool,
    ahead: Ahead,
    behind: u32,
    remote: ?[]const u8,
) []const u8 {
    if (busy) return hang_on;
    const name = remote orelse "the remote";
    return switch (action) {
        .addRemote => "Add the URL of a remote, to publish this repository",
        .publish => must(a.print("Publish this branch to {s}", .{name})),
        .push => {
            const commits = must(a.print("{d} {s}", .{ ahead.commits, plural(ahead.commits, "commit", "commits") }));
            const tags = must(a.print("{d} {s}", .{ ahead.tags, plural(ahead.tags, "tag", "tags") }));
            if (ahead.tags == 0) return must(a.print("Push {s} to {s}", .{ commits, name }));
            if (ahead.commits == 0) return must(a.print("Push {s} to {s}", .{ tags, name }));
            return must(a.print("Push {s} and {s} to {s}", .{ commits, tags, name }));
        },
        .pull => must(a.print("Pull {d} {s} from {s}", .{ behind, plural(behind, "commit", "commits"), name })),
        .fetch => must(a.print("Fetch the latest changes from {s}", .{name})),
    };
}

/// `verb` and the remote it acts on, if it is known: "Fetch origin", "Fetch".
fn named(a: Allocator, verb: []const u8, remote: ?[]const u8) []const u8 {
    const name = remote orelse return verb;
    return must(a.print("{s} {s}", .{ verb, name }));
}

/// The counts of the remote's button: "2↑", "1↓", "2↑ 1↓"; null while both are 0. What is ahead
/// counts the commits and the tags that wait for the push, as GitHub Desktop counts them (ADR 0253).
pub fn remoteBadge(a: Allocator, ahead: u32, behind: u32) ?[]const u8 {
    if (ahead == 0 and behind == 0) return null;
    if (behind == 0) return must(a.print("{d}\u{2191}", .{ahead}));
    if (ahead == 0) return must(a.print("{d}\u{2193}", .{behind}));
    return must(a.print("{d}\u{2191} {d}\u{2193}", .{ ahead, behind }));
}

/// The items of the menu under the remote's button, which name `remote` where it is known.
pub fn remoteMenu(a: Allocator, remote: ?[]const u8) struct { t.MenuItem, t.MenuItem } {
    const name = remote orelse "the remote";
    return .{
        .{
            .title = named(a, "Fetch", remote),
            .description = must(a.print("Fetch the latest changes from {s}", .{name})),
        },
        .{
            .title = named(a, "Force push", remote),
            .description = must(a.print("Overwrite any changes on {s} with your local changes", .{name})),
        },
    };
}

/// The item of the menu of a remote's row that fetches it: "Fetch upstream".
pub fn fetchRemote(a: Allocator, remote: []const u8) []const u8 {
    return named(a, "Fetch", remote);
}

test "the remote's button and menu name the remote where it is known" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("Fetch origin", remoteButton(a, .fetch, null, "origin"));
    try expectEqualStrings("Pull", remoteButton(a, .pull, null, null));
    try expectEqualStrings("Publish branch", remoteButton(a, .publish, null, "origin"));
    try expectEqualStrings("Pushing to upstream", remoteButton(a, .push, .@"Op.ForcePush", "upstream"));
    try expectEqualStrings("2\u{2191} 1\u{2193}", remoteBadge(a, 2, 1).?);
    try std.testing.expectEqual(null, remoteBadge(a, 0, 0));
    try expectEqualStrings("Force push origin", remoteMenu(a, "origin")[1].title);
    try expectEqualStrings("Push 1 commit to origin", remoteHelp(a, .push, false, .{ .commits = 1 }, 0, "origin"));
    // The tags that wait for the push are counted with the commits (ADR 0253).
    const both = remoteHelp(a, .push, false, .{ .commits = 2, .tags = 1 }, 0, "origin");
    try expectEqualStrings("Push 2 commits and 1 tag to origin", both);
    const tags = remoteHelp(a, .push, false, .{ .commits = 0, .tags = 2 }, 0, "origin");
    try expectEqualStrings("Push 2 tags to origin", tags);
    try expectEqualStrings("Pull 2 commits from the remote", remoteHelp(a, .pull, false, .{ .commits = 0 }, 2, null));
    const fetch = remoteHelp(a, .fetch, false, .{ .commits = 0 }, 0, "origin");
    try expectEqualStrings("Fetch the latest changes from origin", fetch);
    const publish = remoteHelp(a, .publish, false, .{ .commits = 0 }, 0, "origin");
    try expectEqualStrings("Publish this branch to origin", publish);
    try expectEqualStrings("Hang on\u{2026}", remoteHelp(a, .push, true, .{ .commits = 1 }, 0, "origin"));
}
