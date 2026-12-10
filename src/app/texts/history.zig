//! The words of the history: its header, its search, the comparison with another branch
//! and its strategies, a commit's menu, and the move of commits by the
//! keyboard.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const M = core.M;
const t = core.t;
const must = uim.must;
const words = @import("words.zig");
const plural = words.plural;
const listed = words.listed;

/// What the history's header counts while the first page of a branch loads.
pub const loading = "Loading\u{2026}";

/// A commit's signature as its details show it, in the words of what git says of it, with its
/// signer and its key, and how it stands, as Tower's mark of a signature shows it: green, yellow or
/// red (docs/decisions.md).
pub fn signatureLine(a: Allocator, signature: t.Signature) t.SignatureLine {
    const standing: t.SignatureStanding, const text: []const u8 = switch (signature.check) {
        .good => .{ .good, "Good signature" },
        .untrusted => .{ .doubtful, "Signed with a key that is not trusted" },
        .expired => .{ .doubtful, "Good signature that has expired" },
        .expiredKey => .{ .doubtful, "Signed with a key that has expired" },
        .revokedKey => .{ .bad, "Signed with a key that was revoked" },
        .missingKey => .{ .doubtful, "Signed, and can't be checked: the key is missing" },
        .bad => .{ .bad, "Bad signature" },
        .unchecked => .{ .doubtful, switch (signature.format) {
            .ssh => "Signed, and can't be checked: git has no allowed signers file",
            .openpgp => "Signed, and can't be checked",
        } },
    };
    const kind = signature.format.text();
    const key = if (signature.key) |id| must(a.print("{s} key {s}", .{ kind, id })) else "";
    const detail = if (signature.signer) |signer|
        (if (key.len != 0) must(a.print("{s} · {s}", .{ signer, key })) else signer)
    else
        key;
    return .{ .standing = standing, .text = text, .detail = detail };
}

/// How many commits a history has: "1 commit", "70 commits".
pub fn commitCount(a: Allocator, count: usize) []const u8 {
    return must(a.print("{d} {s}", .{ count, plural(count, "commit", "commits") }));
}

/// The bar over the history of a branch behind its parent: "feature/ui is 2 commits behind its
/// parent feature/api." (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
pub fn behindParent(a: Allocator, branch: []const u8, count: usize, parent: []const u8) []const u8 {
    return must(a.print("{s} is {s} behind its parent {s}.", .{ branch, commitCount(a, count), parent }));
}

/// What the history lists while it lists the commits that changed a file: "History of
/// src/app.zig".
pub fn fileHistory(a: Allocator, path: []const u8) []const u8 {
    return must(a.print("History of {s}", .{path}));
}

/// Who the history lists the commits of: "Commits by Ada Lovelace".
pub fn authorFilter(a: Allocator, who: []const u8) []const u8 {
    return must(a.print("Commits by {s}", .{who}));
}

/// The item of a commit's menu that lists its author's commits: "Show Commits by Ada Lovelace".
pub fn showCommitsBy(a: Allocator, who: []const u8) []const u8 {
    return must(a.print("Show Commits by {s}", .{who}));
}

/// How many commits of one person the history lists: "No commits by Ada Lovelace", "1 commit by
/// Ada Lovelace", "12 commits by Ada Lovelace".
pub fn commitsBy(a: Allocator, count: usize, who: []const u8) []const u8 {
    if (count == 0) return must(a.print("No commits by {s}", .{who}));
    return must(a.print("{d} {s} by {s}", .{ count, plural(count, "commit", "commits"), who }));
}

/// How many commits a search of the history found: "No commits found", "1 commit found",
/// "12 commits found".
pub fn commitsFound(a: Allocator, count: usize) []const u8 {
    if (count == 0) return "No commits found";
    return must(a.print("{d} {s} found", .{ count, plural(count, "commit", "commits") }));
}

/// How many entries the reflog lists: "No entries", "1 entry", "12 entries".
pub fn reflogCount(a: Allocator, count: usize) []const u8 {
    if (count == 0) return M.texts.no_reflog_entries;
    return must(a.print("{d} {s}", .{ count, plural(count, "entry", "entries") }));
}

/// The line under what moved HEAD in a row of the reflog: the commit's short sha and its summary,
/// and when HEAD moved there: "4e99f16 Fix it · 3 hours ago".
pub fn reflogByline(a: Allocator, short_sha: []const u8, summary: []const u8, moved: []const u8) []const u8 {
    if (summary.len == 0) return must(a.print("{s} \u{00b7} {s}", .{ short_sha, moved }));
    return must(a.print("{s} {s} \u{00b7} {s}", .{ short_sha, summary, moved }));
}

/// What moved HEAD to an entry of the reflog, and when, as the detail says it:
/// "reset: moving to HEAD~1 · 3 hours ago".
pub fn reflogMoved(a: Allocator, subject: []const u8, moved: []const u8) []const u8 {
    if (subject.len == 0) return moved;
    return must(a.print("{s} \u{00b7} {s}", .{ subject, moved }));
}

/// The help and what VoiceOver says of the button of a commit's description, by whether the
/// description is expanded: GitHub Desktop's tooltips, and its labels with the description named,
/// which the button alone shows whole (`expandable-commit-summary.tsx`).
pub fn descriptionToggle(expanded: bool) t.DescriptionToggle {
    return if (expanded)
        .{ .expanded = true, .help = "Collapse", .label = "Collapse commit description" }
    else
        .{ .expanded = false, .help = "Expand", .label = "Expand commit description" };
}

/// The title of the button that opens the list of the branches to compare with: "Compare" while
/// none is compared, "Compare: topic" while `compared`, "topic", is.
pub fn compareTitle(a: Allocator, compared: ?[]const u8) []const u8 {
    const branch = compared orelse return "Compare";
    return must(a.print("Compare: {s}", .{branch}));
}

/// A tab of a comparison with the number of its commits: "Ahead (1)", "Behind (2)".
pub fn compareTab(a: Allocator, tab: t.CompareTab, count: usize) []const u8 {
    return must(a.print("{s} ({d})", .{ if (tab == .ahead) "Ahead" else "Behind", count }));
}

/// The counts of a branch to compare with, behind first, as GitHub Desktop's
/// `CompareBranchListItem` shows them: "0↓ 3↑".
pub fn compareBadge(a: Allocator, counts: t.AheadBehind) []const u8 {
    return must(a.print("{d}↓ {d}↑", .{ counts.behind, counts.ahead }));
}

/// What the tab `tab` of the comparison with `branch` says while it lists no commit.
pub fn compareEmpty(a: Allocator, tab: t.CompareTab, branch: []const u8) []const u8 {
    return switch (tab) {
        .behind => must(a.print("Your branch is up to date with the compared branch ({s})", .{branch})),
        .ahead => must(a.print("The compared branch ({s}) is up to date with your branch", .{branch})),
    };
}

/// What the comparison's button does by `strategy`: bring the `behind` commits of `branch` into
/// `current`, which has `ahead` commits `branch` hasn't.
pub fn compareMerge(
    a: Allocator,
    strategy: t.MergeStrategy,
    behind: usize,
    ahead: usize,
    branch: []const u8,
    current: []const u8,
) []const u8 {
    const commits = plural(behind, "commit", "commits");
    return switch (strategy) {
        .merge => must(a.print("This will merge {d} {s} from {s} into {s}", .{ behind, commits, branch, current })),
        .squash => must(a.print("This will squash {d} {s} from {s} into one commit on {s}", .{
            behind, commits, branch, current,
        })),
        .rebase => if (ahead == 0)
            must(a.print("This will move {s} up to {s}", .{ current, branch }))
        else
            must(a.print("This will update {s} by applying its {d} {s} on top of {s}", .{
                current, ahead, plural(ahead, "commit", "commits"), branch,
            })),
    };
}

/// git refuses to merge two branches with no commit in common, as GitHub Desktop says it.
pub const unrelated_histories = "Unable to merge unrelated histories in this repository";

/// What git foresees of bringing `branch` into `current` by `strategy`, where it says more than the
/// commits brought, in GitHub Desktop's words of its merge dialog and its comparison: that it
/// checks, that `files` files will conflict, or that it can't merge; null where it merges without
/// a conflict. A rebase applies the commits one by one, and may conflict where the merge of the
/// two does not, or not where it does: its conflicts are foreseen as likely, which GitHub Desktop
/// doesn't foresee (docs/decisions.md, "A merge says beforehand whether it conflicts").
pub fn foreseen(
    a: Allocator,
    strategy: t.MergeStrategy,
    preview: t.MergePreview,
    files: u32,
    branch: []const u8,
    current: []const u8,
) ?[]const u8 {
    const what = plural(files, "file", "files");
    return switch (preview) {
        .loading => switch (strategy) {
            .merge, .squash => "Checking for ability to merge automatically\u{2026}",
            .rebase => "Checking for ability to rebase automatically\u{2026}",
        },
        .conflicts => switch (strategy) {
            .merge, .squash => must(a.print("There will be {d} conflicted {s} when merging {s} into {s}", .{
                files, what, branch, current,
            })),
            .rebase => must(a.print("There will likely be {d} conflicted {s} when rebasing {s} onto {s}", .{
                files, what, current, branch,
            })),
        },
        .unrelated => unrelated_histories,
        .clean => null,
    };
}

/// The compared branch where no comparison names one.
pub const the_compared_branch = "the compared branch";

/// What `strategy` does with the compared `branch` and the current branch `current`, as the menu
/// of the strategies describes it, whatever the commits are.
pub fn strategyDescription(
    a: Allocator,
    strategy: t.MergeStrategy,
    branch: []const u8,
    current: []const u8,
) []const u8 {
    return switch (strategy) {
        .merge => must(a.print("The commits of {s} are added to {s} with a merge commit", .{ branch, current })),
        .squash => must(a.print("The commits of {s} are combined into one commit on {s}", .{ branch, current })),
        .rebase => must(a.print("The commits of {s} are applied again on top of {s}", .{ current, branch })),
    };
}

/// The item of a commit's menu that deletes its `tags`: "Delete Tag v1", "Delete Tags v1 and v2".
pub fn deleteTags(a: Allocator, tags: []const []const u8) ?[]const u8 {
    if (tags.len == 0) return null;
    return must(a.print("Delete {s} {s}", .{ plural(tags.len, "Tag", "Tags"), listed(a, tags) }));
}

/// The item of a commit's menu that exports the files of its tag `tag`: "Export v1.0 as ZIP…".
pub fn exportTag(a: Allocator, tag: []const u8) []const u8 {
    return must(a.print("Export {s} as ZIP\u{2026}", .{tag}));
}

/// The name of the file Export as ZIP… and Save as Patch… propose: the repository's folder `name`
/// and `what`, a short SHA or the name of a ref, a slash of which becomes a dash, with the
/// extension of `kind`: "gitdesk-1a2b3c4.zip", "gitdesk-feature-login.zip".
pub fn savedName(a: Allocator, name: []const u8, what: []const u8, kind: t.SavedFile) []const u8 {
    const ref = must(a.dupe(u8, what));
    std.mem.replaceScalar(u8, ref, '/', '-');
    return must(a.print("{s}-{s}.{s}", .{ name, ref, @tagName(kind) }));
}

/// The item of a commit's menu that moves `count` commits by the keyboard: "Reorder Commit",
/// "Reorder 3 Commits…"
/// (docs/adr/index.md#0184).
pub fn reorderCommits(a: Allocator, count: usize) []const u8 {
    if (count == 1) return M.texts.reorder_commit;
    return must(a.print("Reorder {d} Commits\u{2026}", .{count}));
}

/// What a move by the keyboard moves, as its hint says it: "Moving: Fix it" of one commit by its
/// `summary`, "Moving 3 commits". It names no key.
pub fn moving(a: Allocator, count: usize, summary: ?[]const u8) []const u8 {
    if (count == 1) if (summary) |one| return must(a.print("Moving: {s}", .{one}));
    return must(a.print("Moving {d} {s}", .{ count, plural(count, "commit", "commits") }));
}

test "a commit's menu names its tags, and the history counts its commits" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Delete Tags v1 and v2", deleteTags(a, &.{ "v1", "v2" }).?);
    try std.testing.expectEqualStrings("1 commit", commitCount(a, 1));
}

test "a move by the keyboard words its item by the commits it moves, and its hint names no key" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("Reorder Commit", reorderCommits(a, 1));
    try std.testing.expectEqualStrings("Reorder 3 Commits\u{2026}", reorderCommits(a, 3));
    try std.testing.expectEqualStrings("Moving: Fix it", moving(a, 1, "Fix it"));
    try std.testing.expectEqualStrings("Moving 1 commit", moving(a, 1, null));
    try std.testing.expectEqualStrings("Moving 2 commits", moving(a, 2, null));
}
