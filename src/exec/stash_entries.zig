//! git's stack of stashes read into the entries that name a branch. A stash is of the branch it
//! was made on, which its message names with GitHub Desktop's marker, `!!GitHub_Desktop<branch>`;
//! a branch's stash is the newest entry of its name, and an entry without the marker is no
//! branch's (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).

const std = @import("std");
const Allocator = std.mem.Allocator;

/// What GitHub Desktop writes before the branch, in `<` and `>`, into the message of a stash it
/// makes: `createDesktopStashMessage` in `app/src/lib/git/stash.ts` of `desktop/desktop`.
const marker = "!!GitHub_Desktop";

/// The message of a stash of `branch`.
pub fn messageOf(a: Allocator, branch: []const u8) Allocator.Error![]const u8 {
    return a.print(marker ++ "<{s}>", .{branch});
}

/// The branch the reflog message of a stash names with the marker, as GitHub Desktop reads it
/// (`/!!GitHub_Desktop<(.+)>$/`): from after the first marker to the `>` that ends the message.
/// Null for a message without the marker or without a branch in it.
fn branchOf(message: []const u8) ?[]const u8 {
    const opening = marker ++ "<";
    const at = std.mem.find(u8, message, opening) orelse return null;
    const rest = message[at + opening.len ..];
    if (rest.len < 2 or rest[rest.len - 1] != '>') return null;
    const branch = rest[0 .. rest.len - 1];
    if (std.mem.findScalar(u8, branch, '\n') != null) return null;
    return branch;
}

/// An entry of git's stack of stashes that names a branch.
pub const Entry = struct {
    /// Where it lies on the stack, `refs/stash@{<n>}`: what `git stash pop` and `drop` take.
    place: []const u8,
    /// Its commit, which doesn't move as entries above it come and go.
    sha: []const u8,
    branch: []const u8,
};

/// The entries of git's stack of stashes and their reflog messages, newest first: three fields
/// that NUL ends each, which no message holds.
pub const list_args = [_][]const u8{
    "log",                       "-g",               "-z",         "--no-color", "--no-show-signature",
    "--format=%gD%x00%H%x00%gs", "--end-of-options", "refs/stash", "--",
};

/// Reads the output of `list_args`, and keeps the entries that name a branch.
pub fn parseEntries(a: Allocator, text: []const u8) Allocator.Error![]const Entry {
    var list: std.ArrayList(Entry) = .empty;
    var fields = std.mem.splitScalar(u8, text, 0);
    while (fields.next()) |place| {
        const sha = fields.next() orelse break;
        const message = fields.next() orelse break;
        const trimmed = std.mem.trimStart(u8, place, "\r\n");
        if (trimmed.len == 0) continue;
        const branch = branchOf(message) orelse continue;
        try list.append(a, .{ .place = trimmed, .sha = sha, .branch = branch });
    }
    return list.items;
}

/// The newest entry of `branch` among `listed`, null where it has none.
pub fn ofBranch(listed: []const Entry, branch: []const u8) ?Entry {
    for (listed) |entry| if (std.mem.eql(u8, entry.branch, branch)) return entry;
    return null;
}

/// The entry whose commit is `sha` among `listed`.
pub fn bySha(listed: []const Entry, sha: []const u8) ?Entry {
    for (listed) |entry| if (std.mem.eql(u8, entry.sha, sha)) return entry;
    return null;
}

test "a stash names its branch with GitHub Desktop's marker, and one without it names none" {
    try std.testing.expectEqualStrings("main", branchOf("On main: !!GitHub_Desktop<main>").?);
    try std.testing.expectEqualStrings("feature/x", branchOf("!!GitHub_Desktop<feature/x>").?);
    // The branch ends at the `>` that ends the message, one in the name too.
    try std.testing.expectEqualStrings("a>b", branchOf("On a>b: !!GitHub_Desktop<a>b>").?);
    try std.testing.expectEqual(null, branchOf("WIP on main: 1234567 Add a"));
    try std.testing.expectEqual(null, branchOf("On main: GitDesk"));
    try std.testing.expectEqual(null, branchOf("On main: !!GitHub_Desktop<>"));
    try std.testing.expectEqual(null, branchOf("On main: !!GitHub_Desktop<main> and more"));
}

test "the entries of the stack are those that name a branch, newest first" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "refs/stash@{0}\x00a1\x00On (no branch): x\x00" ++
        "\nrefs/stash@{1}\x00b2\x00On main: !!GitHub_Desktop<main>\x00" ++
        "\nrefs/stash@{2}\x00c3\x00WIP on main: 1234567 Add a\x00" ++
        "\nrefs/stash@{3}\x00d4\x00On main: !!GitHub_Desktop<main>\x00" ++
        "\nrefs/stash@{4}\x00e5\x00On topic: !!GitHub_Desktop<topic>\x00";
    const listed = try parseEntries(arena.allocator(), text);
    try std.testing.expectEqual(3, listed.len);
    const main = ofBranch(listed, "main").?;
    try std.testing.expectEqualStrings("refs/stash@{1}", main.place);
    try std.testing.expectEqualStrings("b2", main.sha);
    try std.testing.expectEqualStrings("refs/stash@{4}", ofBranch(listed, "topic").?.place);
    try std.testing.expectEqual(null, ofBranch(listed, "other"));
}
