//! The `fixup!` and `squash!` commits of the current branch, which an autosquash folds into the
//! commits they name, as git's `--autosquash` finds them (`todo_list_rearrange_squash` of git's
//! `sequencer.c`): the summary after its prefixes names an older commit by the start of its sha,
//! by its whole summary, else by the start of its summary, the oldest such commit; a commit that
//! names a `fixup!` or a `squash!` is folded where that one is. Only the loaded commits that can
//! be written again are read, as a reorder writes no merge again
//! (docs/adr/index.md#0108). The functions are the window's (`core.Window`), which names each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const t = core.t;
const must = uim.must;
/// The model of the window whose branch is folded.
const Window = core.Window;

/// A commit's summary as a `fixup!` or a `squash!` reads it: how it is folded, by its first
/// prefix, and what names the commit it is folded into, after every prefix.
const Fixup = struct {
    how: t.FixupKind,
    names: []const u8,
};

/// The prefixes git's `--fixup` and `--squash` write before the summary they name.
const prefixes = [_]struct { []const u8, t.FixupKind }{ .{ "fixup! ", .fixup }, .{ "squash! ", .squash } };

/// `summary` as a `fixup!` or a `squash!`; null for another commit's.
fn fixupOf(summary: []const u8) ?Fixup {
    var how: ?t.FixupKind = null;
    var rest = summary;
    strip: while (true) {
        for (prefixes) |prefix| if (std.mem.startsWith(u8, rest, prefix[0])) {
            if (how == null) how = prefix[1];
            rest = rest[prefix[0].len..];
            continue :strip;
        };
        break;
    }
    return .{ .how = how orelse return null, .names = rest };
}

/// The place, among `commits`, newest first, of the commit the one at `at` is folded into: the
/// oldest that its summary names among those older than it, and where that one is folded too, the
/// one it is folded into. Null for a commit that is no `fixup!` or `squash!`, and for one that
/// names none.
fn targetOf(commits: []const t.CommitInfo, at: usize) ?usize {
    const fixup = fixupOf(commits[at].summary) orelse return null;
    const named = fixup.names;
    if (named.len == 0) return null;
    const older = commits[at + 1 ..];
    // A sha's start, as git looks a word with no space up as a commit; then a whole summary, then
    // the start of one, each the oldest that holds.
    const found: usize = found: {
        if (named.len >= 4 and std.mem.findScalar(u8, named, ' ') == null) {
            var i = older.len;
            while (i > 0) {
                i -= 1;
                if (std.ascii.startsWithIgnoreCase(older[i].sha, named)) break :found i;
            }
        }
        var i = older.len;
        while (i > 0) {
            i -= 1;
            if (std.mem.eql(u8, older[i].summary, named)) break :found i;
        }
        i = older.len;
        while (i > 0) {
            i -= 1;
            if (std.mem.startsWith(u8, older[i].summary, named)) break :found i;
        }
        return null;
    };
    const place = at + 1 + found;
    return targetOf(commits, place) orelse place;
}

/// The loaded commits of the current branch that an autosquash can write again, newest first.
fn rewritable(app: *const Window) []const t.CommitInfo {
    const loaded = app.history.commits.get() orelse return &.{};
    return loaded[0..@min(loaded.len, app.rewritableCount())];
}

/// Whether the loaded commits of the current branch hold a `fixup!` or a `squash!` commit that an
/// autosquash folds in.
pub fn hasFixups(app: *const Window) bool {
    const commits = rewritable(app);
    for (0..commits.len) |at| if (targetOf(commits, at) != null) return true;
    return false;
}

/// The place, among the loaded commits, of the oldest commit an autosquash folds a commit into;
/// null where it folds none.
pub fn oldestFoldedInto(app: *const Window) ?usize {
    const commits = rewritable(app);
    var oldest: ?usize = null;
    for (0..commits.len) |at| if (targetOf(commits, at)) |place| {
        oldest = @max(oldest orelse place, place);
    };
    return oldest;
}

/// The folds of an autosquash of the loaded commits of the current branch: each commit a commit
/// is folded into, oldest first, with those folded into it, oldest first. Allocated in `a`.
pub fn folds(a: Allocator, app: *const Window) []const t.Fold {
    const commits = rewritable(app);
    var onto: std.ArrayList(usize) = .empty;
    var into: std.ArrayList(std.ArrayList(t.Folded)) = .empty;
    var at = commits.len;
    while (at > 0) {
        at -= 1;
        const place = targetOf(commits, at) orelse continue;
        const fold = for (onto.items, 0..) |known, i| {
            if (known == place) break i;
        } else fold: {
            must(onto.append(a, place));
            must(into.append(a, .empty));
            break :fold onto.items.len - 1;
        };
        const how = fixupOf(commits[at].summary).?.how;
        must(into.items[fold].append(a, .{ .sha = must(a.dupe(u8, commits[at].sha)), .how = how }));
    }
    const out = must(a.alloc(t.Fold, onto.items.len));
    for (out, onto.items, into.items) |*fold, place, folded| {
        fold.* = .{ .onto = must(a.dupe(u8, commits[place].sha)), .commits = folded.items };
    }
    return out;
}

fn info(sha: []const u8, summary: []const u8) t.CommitInfo {
    return .{ .sha = sha, .summary = summary, .pushed = false, .tags = &.{} };
}

test "a summary after its prefixes names the commit it is folded into, as git's autosquash reads it" {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(null, fixupOf("Add a"));
    try expectEqual(.fixup, fixupOf("fixup! Add a").?.how);
    try std.testing.expectEqualStrings("Add a", fixupOf("squash! fixup! Add a").?.names);
    try expectEqual(.squash, fixupOf("squash! fixup! Add a").?.how);
    // Newest first: each names an older commit.
    const commits = [_]t.CommitInfo{
        info("6666", "fixup! fixup! Add b"),
        info("5555", "squash! 1111aa"),
        info("4444", "fixup! Add"),
        info("3333", "fixup! Add b"),
        info("2222", "Add b"),
        info("1111aaaa", "Add a"),
        info("0000", "fixup! Nothing"),
    };
    try expectEqual(4, targetOf(&commits, 3).?);
    // A fixup of a fixup is folded where that one is.
    try expectEqual(4, targetOf(&commits, 0).?);
    try expectEqual(5, targetOf(&commits, 1).?);
    // The start of a summary: the oldest commit that starts with it.
    try expectEqual(5, targetOf(&commits, 2).?);
    try expectEqual(null, targetOf(&commits, 4));
    try expectEqual(null, targetOf(&commits, 6));
}
