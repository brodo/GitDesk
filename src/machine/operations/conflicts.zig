//! The operations on conflicts: resolve a file, and continue, skip or abort the command that
//! stopped at them.

const uim = @import("uim");
const t = @import("../../types.zig");
const kept = @import("../kept.zig");
const head_moves = @import("head_moves.zig");

/// The operations of the area, those with effects keeping what `kept.Of` gives between their
/// steps.
pub const operations: []const uim.def.Operation = &.{
    // Take the head or the incoming side of a file, or undo that choice.
    .{
        .name = .@"Op.ResolveConflictedFile",
        .effects = &.{ .@"Git.ResolveFile", .@"Git.Status", .@"Git.Diff" },
        .then = .stay,
        .params = t.Path,
        .request = t.ResolveConflictRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Open a conflicted file in an editor/Finder/terminal.
    .{
        .name = .@"Op.OpenConflictExternally",
        .effects = &.{.@"External.Open"},
        .then = .stay,
        .params = t.MaybePath,
        .request = t.OpenRequest,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    // Merge a conflicted file in the merge tool the settings name: the window waits until the tool
    // closes, and the cancel stops waiting, the file as it was. git adds the file where the tool
    // saved it, and its conflict is read again (docs/decisions.md).
    .{
        .name = .@"Op.OpenInMergeTool",
        .effects = &.{ .@"Git.MergeTool", .@"Git.Status", .@"Git.Diff" },
        .then = .stay,
        .cancellable = true,
        .params = t.Path,
        .request = t.MergeToolRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Commit the merge / continue the rebase, cherry-pick or revert; one that stops at the
    // next step has done what it was asked (ADR 0187).
    .{
        .name = .@"Op.ContinueOperation",
        .effects = head_moves.effects(&.{ .@"Git.Continue", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .to(.@"Stopped.Route"),
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Leave out the patch a `git am` or a rebase that applies patches stopped at, which is not
    // applied: the next one is applied, or stops, or the operation is over
    // (docs/adr/index.md#0177,
    // docs/adr/index.md#0181,
    // docs/adr/index.md#0187).
    .{
        .name = .@"Op.SkipPatch",
        .effects = head_moves.effects(&.{ .@"Git.Skip", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
        .then = .to(.@"Stopped.Route"),
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .replace(.ConflictsDialog) }},
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Abort the merge/rebase/cherry-pick/revert/patches: the branch, the index and the files it
    // changed go back to where it began.
    .{
        .name = .@"Op.AbortOperation",
        .then = .home,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = head_moves.effects(&.{ .@"Git.Abort", .@"Git.Status", .@"Git.Diff", .@"Git.Compare" }),
    },
};
